# frozen_string_literal: true

# Runs the ingestion pipeline as resumable steps.
class ProcessDocumentJob < ApplicationJob
  include ActiveJob::Continuable

  queue_as :default

  # Rails checks handlers last to first, so the most specific goes last.
  retry_on StandardError, attempts: 3, wait: :polynomially_longer
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :polynomially_longer
  discard_on ActiveRecord::RecordNotFound

  # Runs when retries are exhausted, a non-retryable error is raised, or the job is discarded.
  after_discard do |_job, _error|
    fail_document
  end

  def perform(document_id)
    @document_id = document_id

    step :chunk
  end

  private

  attr_reader :document_id

  def chunk
    document = current_document
    return if document.nil?

    document.processing!
    chunks = extract_chunks(document)
    return document.mark_failed!(:no_text) if chunks.empty?

    replace_chunks(document, chunks, embed(chunks))
    document.processed!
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

  def current_document
    Document.find_by(id: document_id)
  end

  def fail_document
    Document.find_by(id: arguments.first)&.mark_failed!(:processing_error)
  end
end
