# frozen_string_literal: true

class DocumentChunk < ApplicationRecord
  belongs_to :document
  has_many :message_citations, dependent: :destroy
  has_many :messages, through: :message_citations

  has_neighbors :embedding

  default_scope { order(:position) }

  validates :content, presence: true
  validates :position, presence: true
  validates :page_number, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
end
