# frozen_string_literal: true

class Document < ApplicationRecord
  SUPPORTED_CONTENT_TYPES = %w[text/plain text/markdown application/pdf].freeze
  FAILURE_REASONS = { no_text: "no_text", processing_error: "processing_error" }.freeze

  belongs_to :user
  has_one_attached :file
  has_many :document_chunks, dependent: :destroy

  attr_accessor :best_chunk

  enum :status, { pending: "pending", processing: "processing", processed: "processed", failed: "failed" }

  before_save :handle_file_change
  before_save :clear_failure_reason_on_non_failure
  after_commit :enqueue_processing_jobs, on: %i[create update], if: -> { @file_changed }

  validates :title, presence: true
  validates :status, presence: true
  validate :accepted_content_type

  def mark_failed!(reason)
    update!(status: :failed, failure_reason: FAILURE_REASONS.fetch(reason))
  end

  private

  def handle_file_change
    return unless attachment_changes.key?("file")

    @file_changed = true
    if persisted?
      self.status = :pending
      self.summary = nil
    end
  end

  def enqueue_processing_jobs
    @file_changed = false
    SummarizeDocumentJob.perform_later(id)
    ChunkDocumentJob.perform_later(id)
  end

  def clear_failure_reason_on_non_failure
    self.failure_reason = nil if status_changed? && !failed?
  end

  def accepted_content_type
    return unless file.attached?
    return if SUPPORTED_CONTENT_TYPES.include?(file.blob.content_type)

    errors.add(:file, :content_type_invalid, message: "has an invalid content type")
  end
end
