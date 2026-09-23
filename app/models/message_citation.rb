# frozen_string_literal: true

class MessageCitation < ApplicationRecord
  belongs_to :message
  belongs_to :document_chunk

  scope :with_document, -> { includes(document_chunk: :document).order(:position) }

  validates :position, presence: true, uniqueness: { scope: :message_id }
  validates :document_chunk_id, uniqueness: { scope: :message_id }
end
