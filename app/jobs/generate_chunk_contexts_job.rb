# frozen_string_literal: true

class GenerateChunkContextsJob < ApplicationJob
  class SummaryNotReadyError < StandardError; end

  queue_as :default

  # find_by + nil guard is used instead of find, so this never fires in practice,
  # but all jobs must declare discard_on per project conventions.
  discard_on ActiveRecord::RecordNotFound
  # SummarizeDocumentJob (Sonnet) and ChunkDocumentJob run in parallel; the summary may
  # not exist yet when this job starts. Retry for up to 150 s (30 × 5 s) before giving up.
  retry_on SummaryNotReadyError, attempts: 30, wait: 5.seconds
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    raise SummaryNotReadyError if document.summary.blank?

    DocumentContextualizer.new(document).call
  end
end
