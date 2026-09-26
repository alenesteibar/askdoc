# frozen_string_literal: true

class SummarizeDocumentJob < ApplicationJob
  CONTENT_TRUNCATION_LIMIT = 8000
  SUMMARY_MODEL = "claude-sonnet-4-6"
  SUMMARY_TEMPERATURE = 0.2
  SUMMARY_UNAVAILABLE = "Could not generate summary"
  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are an assistant that summarizes documents. Write a summary of no
    more than 80 words in English, objective and without opinions. Use only
    information present in the document — never add outside context or
    inferences. Preserve the original's degree of certainty: keep proposals
    as proposals, estimates as estimates, and do not present tentative
    statements as decided facts. If the document is empty or unreadable,
    respond with exactly this text: Could not generate summary
  PROMPT

  queue_as :default

  discard_on PDF::Reader::MalformedPDFError
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    content = download_content(document)
    return document.update!(summary: SUMMARY_UNAVAILABLE) if content.blank?

    document.update!(summary: summarize(content))
  end

  private

  def download_content(document)
    DocumentTextExtractor.new(document).call
  end

  def summarize(content)
    RubyLLM.chat(model: SUMMARY_MODEL)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(SUMMARY_TEMPERATURE)
      .ask(content[0, CONTENT_TRUNCATION_LIMIT])
      .content
  end
end
