# frozen_string_literal: true

class DocumentProcessorJob < ApplicationJob
  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(document_id)
    document = Document.find_by(id: document_id)
    return if document.nil?

    document.processing!
    simulate_processing
    document.processed!
  rescue StandardError
    document&.failed!
    raise
  end

  private

  def simulate_processing
    sleep 2
  end
end
