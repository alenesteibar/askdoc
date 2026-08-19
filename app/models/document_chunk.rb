# frozen_string_literal: true

class DocumentChunk < ApplicationRecord
  belongs_to :document

  has_neighbors :embedding

  default_scope { order(:position) }

  validates :content, presence: true
  validates :position, presence: true
end
