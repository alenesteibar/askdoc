# frozen_string_literal: true

class Message < ApplicationRecord
  ROLES = %w[user assistant].freeze

  belongs_to :conversation
  has_many :message_citations, dependent: :destroy
  has_many :cited_chunks, through: :message_citations, source: :document_chunk

  validates :role, inclusion: { in: ROLES }
  validates :content, presence: true

  def cite!(chunks)
    return if chunks.empty?

    transaction do
      chunks.each_with_index do |chunk, i|
        message_citations.create!(document_chunk: chunk, position: i + 1)
      end
    end
  end
end
