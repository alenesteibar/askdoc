# frozen_string_literal: true

class GenerateChunkContextsJob < ApplicationJob
  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = DocumentTextExtractor.new(document).call
    return if content.blank?

    document.document_chunks.each do |chunk|
      next if chunk.chunk_context.present?

      generate_and_update_chunk(content, chunk)
    end
  end

  private

  def generate_and_update_chunk(content, chunk)
    context = ChunkContextGenerator.new(content, chunk.content).call
    chunk.update!(chunk_context: context, embedding: embed_with_context(context, chunk.content))
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[GenerateChunkContextsJob] chunk #{chunk.id} failed: #{e.message}")
  end

  def embed_with_context(context, chunk_content)
    RubyLLM.embed("#{context}\n\n#{chunk_content}").vectors
  end
end
