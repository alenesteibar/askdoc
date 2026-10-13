# frozen_string_literal: true

class Message < ApplicationRecord
  ROLES = %w[user assistant].freeze
  DAILY_QUESTION_LIMIT = 50

  belongs_to :conversation
  has_many :message_citations, dependent: :destroy
  has_many :cited_chunks, through: :message_citations, source: :document_chunk

  enum :status, { pending: "pending", streaming: "streaming", complete: "complete", failed: "failed" }, allow_nil: true

  validates :role, inclusion: { in: ROLES }
  validates :content, presence: true, unless: -> { pending? || streaming? || failed? }

  def cite!(citations)
    return if citations.empty?

    transaction do
      citations.each do |position, chunk|
        message_citations.create!(document_chunk: chunk, position: position)
      end
    end
  end
end
