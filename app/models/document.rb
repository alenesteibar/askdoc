# frozen_string_literal: true

class Document < ApplicationRecord
  SUPPORTED_CONTENT_TYPES = %w[application/pdf].freeze
  MAX_PAGES = 100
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
  validate :page_count_within_limit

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

  # Unreadable PDFs count as nil and are left to the text extractor.
  def page_count_within_limit
    io = pending_upload_io
    return if io.nil?

    count = PdfPageCounter.new(io).call
    return if count.nil? || count <= MAX_PAGES

    errors.add(:file, :too_many_pages, message: "has too many pages (maximum is #{MAX_PAGES})")
  end

  def pending_upload?
    file.attached? && attachment_changes["file"].present?
  end

  # The upload is not stored yet during validation, so read it from the attachable.
  def pending_upload_io
    return unless pending_upload?

    attachable = attachment_changes["file"].attachable
    attachable = attachable[:io] if attachable.is_a?(Hash)
    attachable if attachable.respond_to?(:read) && attachable.respond_to?(:rewind)
  end
end
