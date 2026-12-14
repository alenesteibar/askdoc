# frozen_string_literal: true

# Runs the whole ingestion pipeline: chunk, summarize, contextualize.
# Each step is resumable, and every step aborts when the file was replaced since enqueueing.
class ProcessDocumentJob < ApplicationJob
  include ActiveJob::Continuable

  CHUNK_SEPARATOR = "\n\n"
  SUMMARY_FAILURE_LOG = "[ProcessDocumentJob] %<error>s: summary failed for document %<id>s"

  class StaleDocumentError < StandardError; end

  queue_as :default

  # Rails checks handlers last to first, so the most specific goes last.
  retry_on StandardError, attempts: 3, wait: :polynomially_longer
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :polynomially_longer
  discard_on ActiveRecord::RecordNotFound
  discard_on StaleDocumentError

  # Runs when retries are exhausted, a non-retryable error is raised, or the job is discarded.
  after_discard do |_job, _error|
    fail_document
  end

  def perform(document_id, blob_id)
    @document_id = document_id
    @blob_id = blob_id

    step :chunk
    step :summarize
    step :contextualize
  end

  private

  attr_reader :document_id, :blob_id

  def chunk
    document = current_document!
    return if document.nil?

    document.processing!
    chunks = extract_chunks(document)
    return document.mark_failed!(:no_text) if chunks.empty?

    replace_chunks(document, chunks, embed(chunks))
    document.processed!
  end

  def summarize
    document = current_document!
    return if document.nil? || document.failed?

    document.update!(summary: build_summary(document))
  end

  def contextualize
    document = current_document!
    return if document.nil? || document.failed?

    DocumentContextualizer.new(document).call
  end

  def extract_chunks(document)
    content = DocumentTextExtractor.new(document).call
    content.blank? ? [] : TextChunker.new(content).call
  end

  def embed(chunks)
    RubyLLM.embed(chunks, model: LlmModels::EMBEDDING).vectors
  end

  def replace_chunks(document, chunks, embeddings)
    Document.transaction do
      document.document_chunks.delete_all
      chunks.each_with_index do |text, position|
        document.document_chunks.create!(content: text, embedding: embeddings[position], position: position)
      end
    end
  end

  # Reuses the persisted chunk text so the PDF is parsed only once.
  def build_summary(document)
    content = document.document_chunks.order(:position).pluck(:content).join(CHUNK_SEPARATOR)
    return DocumentSummarizer::SUMMARY_UNAVAILABLE if content.blank?

    DocumentSummarizer.new(content).call
  rescue StandardError => error
    Rails.logger.warn(format(SUMMARY_FAILURE_LOG, error: error.class, id: document.id))
    DocumentSummarizer::SUMMARY_UNAVAILABLE
  end

  def current_document!
    document = Document.find_by(id: document_id)
    raise StaleDocumentError, "file replaced for document #{document_id}" if document && stale?(document)

    document
  end

  def stale?(document)
    document.file.blob&.id != blob_id
  end

  def fail_document
    document = Document.find_by(id: arguments.first)
    return if document.nil? || document.processed? || document.file.blob&.id != arguments.second

    document.mark_failed!(:processing_error)
  end
end
