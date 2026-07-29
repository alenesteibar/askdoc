# frozen_string_literal: true

class SummarizeDocumentJob < ApplicationJob
  CONTENT_TRUNCATION_LIMIT = 8000
  SUMMARY_MODEL = "claude-sonnet-4-6"
  SUMMARY_TEMPERATURE = 0.2
  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are an assistant that summarizes documents. Generate a 2-3 sentence
    summary in English, objective and without opinions. If the document is
    empty or unreadable, respond with exactly this text: Could not generate summary
  PROMPT

  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = download_content(document)
    return if content.blank?

    document.update!(summary: summarize(content))
  end

  private

  def download_content(document)
    document.file.download
  end

  def summarize(content)
    RubyLLM.chat(model: SUMMARY_MODEL)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(SUMMARY_TEMPERATURE)
      .ask(content[0, CONTENT_TRUNCATION_LIMIT])
      .content
  end
end
