# frozen_string_literal: true

class ChunkDocumentJob < ApplicationJob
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
    document = Document.find_by(id: document_id)
    return if document.nil?

    document.processing!

    content = DocumentTextExtractor.new(document).call
    return document.mark_failed!(:no_text) if content.blank?

    chunks = TextChunker.new(content).call
    return document.mark_failed!(:no_text) if chunks.empty?

    embeddings = embed(chunks)
    replace_chunks(document, chunks, embeddings)
    document.processed!
    SummarizeDocumentJob.perform_later(document_id)
  end

  private

  def embed(chunks)
    RubyLLM.embed(chunks, model: LlmModels::EMBEDDING).vectors
  end

  def fail_document
    Document.find_by(id: arguments.first)&.mark_failed!(:processing_error)
  end

  def replace_chunks(document, chunks, embeddings)
    Document.transaction do
      document.document_chunks.delete_all
      chunks.each_with_index do |text, position|
        document.document_chunks.create!(content: text, embedding: embeddings[position], position: position)
      end
    end
  end
end
