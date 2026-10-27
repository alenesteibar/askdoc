# frozen_string_literal: true

class GenerateChunkContextsJob < ApplicationJob
  class SummaryNotReadyError < StandardError; end

  GIVE_UP = lambda do |job, error|
    Rails.logger.warn("[GenerateChunkContextsJob] #{error.class}: retries exhausted for document #{job.arguments.first}")
    Document.find_by(id: job.arguments.first)&.processed!
  end

  queue_as :default

  discard_on ActiveRecord::RecordNotFound

  # SummarizeDocumentJob (Sonnet) and ChunkDocumentJob run in parallel; the summary may
  # not exist yet when this job starts. Retry for up to 150 s (30 × 5 s) before giving up.
  retry_on SummaryNotReadyError, attempts: 30, wait: 5.seconds, &GIVE_UP
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff, &GIVE_UP

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    raise SummaryNotReadyError if document.summary.blank?

    DocumentContextualizer.new(document).call
    document.processed!
  end
end
