# frozen_string_literal: true

module FailureReasonsHelper
  MESSAGE_TEXTS = {
    Message::FAILURE_REASONS[:timeout] => "The answer took too long. Please try asking again.",
    Message::FAILURE_REASONS[:llm_error] => "Something went wrong. Please try again."
  }.freeze

  DOCUMENT_TEXTS = {
    Document::FAILURE_REASONS[:no_text] => "No text could be extracted. Scanned PDFs require OCR, which is not supported.",
    Document::FAILURE_REASONS[:processing_error] => "Something went wrong while processing. Please try re-uploading."
  }.freeze

  DOCUMENT_SHORT_TEXTS = {
    Document::FAILURE_REASONS[:no_text] => "No text found",
    Document::FAILURE_REASONS[:processing_error] => "Processing error"
  }.freeze

  DEFAULT_MESSAGE_TEXT = "Something went wrong."
  DEFAULT_DOCUMENT_TEXT = "Processing failed. Please try re-uploading."
  DEFAULT_DOCUMENT_SHORT_TEXT = "Failed"

  def message_failure_text(message)
    MESSAGE_TEXTS.fetch(message.failure_reason, DEFAULT_MESSAGE_TEXT)
  end

  def document_failure_text(document)
    DOCUMENT_TEXTS.fetch(document.failure_reason, DEFAULT_DOCUMENT_TEXT)
  end

  def document_failure_short_text(document)
    DOCUMENT_SHORT_TEXTS.fetch(document.failure_reason, DEFAULT_DOCUMENT_SHORT_TEXT)
  end
end
