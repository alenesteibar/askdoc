# frozen_string_literal: true

class Document < ApplicationRecord
  SUPPORTED_CONTENT_TYPES = %w[text/plain text/markdown].freeze

  belongs_to :user
  has_one_attached :file
  has_many :document_chunks, dependent: :destroy

  has_neighbors :embedding

  enum :status, { pending: "pending", processing: "processing", processed: "processed", failed: "failed" }

  after_create_commit -> { SummarizeDocumentJob.perform_later(id) }
  after_create_commit -> { GenerateEmbeddingJob.perform_later(id) }
  after_create_commit -> { ChunkDocumentJob.perform_later(id) }

  validates :title, presence: true
  validates :status, presence: true
  validate :accepted_content_type

  private

  def accepted_content_type
    return unless file.attached?
    return if SUPPORTED_CONTENT_TYPES.include?(file.blob.content_type)

    errors.add(:file, :content_type_invalid, message: "has an invalid content type")
  end
end
