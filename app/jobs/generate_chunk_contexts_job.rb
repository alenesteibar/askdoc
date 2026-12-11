# frozen_string_literal: true

class GenerateChunkContextsJob < ApplicationJob
  GIVE_UP = lambda do |job, error|
    Rails.logger.warn("[GenerateChunkContextsJob] #{error.class}: retries exhausted for document #{job.arguments.first}")
  end

  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff, &GIVE_UP

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    DocumentContextualizer.new(document).call
  end
end
