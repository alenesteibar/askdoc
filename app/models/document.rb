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

  before_validation :clear_auto_title_on_title_edit, on: :update, if: :title_changed?
  before_create :assign_provisional_title
  before_save :reset_processing_state_on_file_change
  before_save :clear_failure_reason_on_non_failure

  validates :title, presence: true, on: :update
  validates :status, presence: true
  validates :file, presence: true
  validate :accepted_content_type
  validate :page_count_within_limit

  def mark_failed!(reason)
    update!(status: :failed, failure_reason: FAILURE_REASONS.fetch(reason))
  end

  def enqueue_processing
    return unless file.attached?

    ProcessDocumentJob.perform_later(id, file.blob.id)
  end

  private

  def clear_auto_title_on_title_edit
    self.auto_title = false
  end

  # Runs only after validations pass, so a failed create keeps the title blank.
  def assign_provisional_title
    return unless title.blank?

    self.title = FilenameTitleBuilder.new(file.filename.to_s).call
    self.auto_title = true
  end

  def reset_processing_state_on_file_change
    return unless persisted? && attachment_changes.key?("file")

    self.status = :pending
    clear_summary
  end

  def clear_summary
    self.summary = nil
    self.key_points = []
    self.entities = []
    self.document_type = nil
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
