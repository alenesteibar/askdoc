# frozen_string_literal: true

class Message < ApplicationRecord
  ROLES = %w[user assistant].freeze
  DAILY_QUESTION_LIMIT = 50
  FAILURE_REASONS = { timeout: "timeout", llm_error: "llm_error" }.freeze

  belongs_to :conversation
  has_many :message_citations, dependent: :destroy
  has_many :cited_chunks, through: :message_citations, source: :document_chunk

  enum :status, { pending: "pending", streaming: "streaming", complete: "complete", failed: "failed" }, allow_nil: true

  before_save :clear_failure_reason_on_non_failure

  validates :role, inclusion: { in: ROLES }
  validates :content, presence: true, unless: -> { pending? || streaming? || failed? }

  def mark_failed!(reason, updated_at: nil)
    cols = { status: "failed", failure_reason: FAILURE_REASONS.fetch(reason) }
    cols[:updated_at] = updated_at if updated_at
    update_columns(**cols)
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
