# frozen_string_literal: true

class Message < ApplicationRecord
  ROLES = %w[user assistant].freeze
  DAILY_QUESTION_LIMIT = 50
  FAILURE_REASONS = { timeout: "timeout", llm_error: "llm_error" }.freeze
  FAILURE_TEXTS = {
    FAILURE_REASONS[:timeout] => "The answer took too long. Please try asking again.",
    FAILURE_REASONS[:llm_error] => "Something went wrong. Please try again."
  }.freeze
  DEFAULT_FAILURE_TEXT = "Something went wrong."

  belongs_to :conversation
  has_many :message_citations, dependent: :destroy
  has_many :cited_chunks, through: :message_citations, source: :document_chunk

  enum :status, { pending: "pending", streaming: "streaming", complete: "complete", failed: "failed" }, allow_nil: true

  before_save :clear_failure_reason_on_non_failure

  validates :role, inclusion: { in: ROLES }
  validates :content, presence: true, unless: -> { pending? || streaming? || failed? }

  def mark_failed!(reason)
    update!(status: :failed, failure_reason: FAILURE_REASONS.fetch(reason))
  end

  def failure_text
    FAILURE_TEXTS.fetch(failure_reason, DEFAULT_FAILURE_TEXT)
  end

  def cite!(citations)
    return if citations.empty?

    transaction do
      citations.each do |position, chunk|
        message_citations.create!(document_chunk: chunk, position: position)
      end
    end
  end

  private

  def clear_failure_reason_on_non_failure
    self.failure_reason = nil if status_changed? && !failed?
  end
end
