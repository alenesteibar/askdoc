# frozen_string_literal: true

# Runs the whole ingestion pipeline: chunk, summarize, contextualize, finish.
# The document stays processing until the last step marks it processed.
# Each step is resumable, and every step aborts when the file was replaced since enqueueing.
class ProcessDocumentJob < ApplicationJob
  include ActiveJob::Continuable

  CHUNK_SEPARATOR = "\n\n"
  SUMMARY_FAILURE_LOG = "[ProcessDocumentJob] %<error>s: summary failed for document %<id>s"

  class StaleDocumentError < StandardError; end

  queue_as :default
  limits_concurrency to: 1, key: ->(document_id, _blob_id) { document_id }

  # Rails checks handlers last to first, so the most specific goes last.
  retry_on StandardError, attempts: 3, wait: :polynomially_longer
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :polynomially_longer
  discard_on ActiveRecord::RecordNotFound
  discard_on StaleDocumentError

  # Runs when retries are exhausted, a non-retryable error is raised, or the job is discarded.
  after_discard do |_job, _error|
    resolve_discarded_document
  end

  def perform(document_id, blob_id)
    @document_id = document_id
    @blob_id = blob_id
    @chunk_step_completed = false

    step :chunk
    @chunk_step_completed = true

    step :summarize
    step :contextualize
    step :finish
  end

  private

  def document_id
    @document_id || arguments.first
  end

  def blob_id
    @blob_id || arguments.second
  end

  def chunk
    document = current_document!
    return if document.nil?

    document.processing!
    chunks = extract_chunks(document)
    return mark_no_text(document) if chunks.empty?

    embeddings = embed(chunks)
    save_chunks(document, chunks, embeddings)
  end

  def summarize
    with_active_document do |document|
      attributes = build_summary(document)
      with_current_document_lock(document) { document.update!(attributes) }
    end
  end

  def contextualize
    with_active_document { |document| DocumentContextualizer.new(document).call }
  end

  def finish
    with_active_document do |document|
      with_current_document_lock(document) { document.processed! }
    end
  end

  def extract_chunks(document)
    content = DocumentTextExtractor.new(document).call
    content.blank? ? [] : TextChunker.new(content).call
  end

  def embed(chunks)
    RubyLLM.embed(chunks, model: LlmModels::EMBEDDING, dimensions: LlmModels::EMBEDDING_DIMENSIONS).vectors
  end

  def mark_no_text(document)
    with_current_document_lock(document) { document.mark_failed!(:no_text) }
  end

  def save_chunks(document, chunks, embeddings)
    with_current_document_lock(document) do
      replace_chunks(document, chunks, embeddings)
    end
  end

  def replace_chunks(document, chunks, embeddings)
    document.document_chunks.delete_all
    chunks.each_with_index do |text, position|
      document.document_chunks.create!(content: text, embedding: embeddings[position], position: position)
    end
  end

  # Reuses the persisted chunk text so the PDF is parsed only once.
  def build_summary(document)
    content = document.document_chunks.order(:position).pluck(:content).join(CHUNK_SEPARATOR)
    return unavailable_summary if content.blank?

    DocumentSummarizer.new(content).call
  rescue StandardError => error
    Rails.logger.warn(format(SUMMARY_FAILURE_LOG, error: error.class, id: document.id))
    unavailable_summary
  end

  # A fresh copy, so ActiveRecord never receives the frozen constant's arrays.
  def unavailable_summary
    DocumentSummarizer::UNAVAILABLE_RESULT.deep_dup
  end

  def with_active_document
    document = current_document!
    return if document.nil? || document.failed?

    yield document
  end

  def current_document!
    document = Document.find_by(id: document_id)
    raise_if_stale!(document) if document

    document
  end

  def with_current_document_lock(document)
    document.with_lock do
      raise_if_stale!(document)
      yield
    end
  end

  def raise_if_stale!(document)
    raise StaleDocumentError, "file replaced for document #{document_id}" if stale?(document)
  end

  def stale?(document)
    document.file.blob&.id != blob_id
  end

  # Once chunks exist the document is usable, so exhausted enrichment steps still complete it.
  def resolve_discarded_document
    document = Document.find_by(id: document_id)
    return if document.nil? || document.processed? || stale?(document)

    chunk_step_completed? ? complete_document_after_discard(document) : fail_document(document)
  end

  def chunk_step_completed?
    @chunk_step_completed == true
  end

  def complete_document_after_discard(document)
    with_current_document_lock(document) { document.processed! if document.processing? }
  rescue StaleDocumentError
    nil
  end

  def fail_document(document)
    document.mark_failed!(:processing_error)
  end
end
