# frozen_string_literal: true

class ChunkDocumentJob < ApplicationJob
  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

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

    GenerateChunkContextsJob.perform_later(document.id)
  rescue StandardError
    document&.mark_failed!(:processing_error)
    raise
  end

  private

  def embed(chunks)
    RubyLLM.embed(chunks).vectors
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
