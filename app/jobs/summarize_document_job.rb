# frozen_string_literal: true

class SummarizeDocumentJob < ApplicationJob
  queue_as :default

  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = DocumentTextExtractor.new(document).call
    summary = content.blank? ? DocumentSummarizer::SUMMARY_UNAVAILABLE : DocumentSummarizer.new(content).call
    document.update!(summary: summary)
  end
end
