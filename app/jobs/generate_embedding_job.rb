# frozen_string_literal: true

class GenerateEmbeddingJob < ApplicationJob
  CONTENT_TRUNCATION_LIMIT = 8000

  queue_as :default

  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = document.file.download
    return if content.blank?

    embedding = RubyLLM.embed(content[0, CONTENT_TRUNCATION_LIMIT])
    document.update!(embedding: embedding.vectors)
  end
end
