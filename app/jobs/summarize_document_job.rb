# frozen_string_literal: true

class SummarizeDocumentJob < ApplicationJob
  # Retries exhausted: store the fallback summary so the chain continues.
  GIVE_UP = lambda do |job, error|
    Rails.logger.warn("[SummarizeDocumentJob] #{error.class}: retries exhausted for document #{job.arguments.first}")
    document = Document.find_by(id: job.arguments.first)
    next if document.nil?

    document.update!(summary: DocumentSummarizer::SUMMARY_UNAVAILABLE)
    GenerateChunkContextsJob.perform_later(document.id)
  end

  queue_as :default

  # Rails checks handlers last to first, so the most specific goes last.
  retry_on StandardError, attempts: 3, wait: :polynomially_longer, &GIVE_UP
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :polynomially_longer, &GIVE_UP
  discard_on ActiveRecord::RecordNotFound

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = DocumentTextExtractor.new(document).call
    summary = content.blank? ? DocumentSummarizer::SUMMARY_UNAVAILABLE : DocumentSummarizer.new(content).call
    document.update!(summary: summary)
    enqueue_context_generation(document)
  end

  private

  def enqueue_context_generation(document)
    GenerateChunkContextsJob.perform_later(document.id)
  end
end
