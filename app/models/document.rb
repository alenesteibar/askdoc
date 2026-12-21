# frozen_string_literal: true

class Document < ApplicationRecord
  SUPPORTED_CONTENT_TYPES = %w[application/pdf].freeze
  MAX_PAGES = 100
  FAILURE_REASONS = { no_text: "no_text", processing_error: "processing_error" }.freeze
  FAILURE_TEXTS = {
    FAILURE_REASONS[:no_text] => "No text could be extracted. Scanned PDFs require OCR, which is not supported.",
    FAILURE_REASONS[:processing_error] => "Something went wrong while processing. Please try re-uploading."
  }.freeze
  FAILURE_SHORT_TEXTS = {
    FAILURE_REASONS[:no_text] => "No text found",
    FAILURE_REASONS[:processing_error] => "Processing error"
  }.freeze
  DEFAULT_FAILURE_TEXT = "Processing failed. Please try re-uploading."
  DEFAULT_FAILURE_SHORT_TEXT = "Failed"
  KEY_POINT_LABEL_PATTERN = /\A([^:.!?]{1,60}:)\s+(.+)\z/m
  KeyPoint = Data.define(:label, :body)

  belongs_to :user
  has_one_attached :file
  has_many :document_chunks, dependent: :destroy

  attr_accessor :best_chunk

  enum :status, { pending: "pending", processing: "processing", processed: "processed", failed: "failed" }

  before_save :reset_processing_state_on_file_change
  before_save :clear_failure_reason_on_non_failure

  validates :title, presence: true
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

  def failure_text
    FAILURE_TEXTS.fetch(failure_reason, DEFAULT_FAILURE_TEXT)
  end

  def failure_short_text
    FAILURE_SHORT_TEXTS.fetch(failure_reason, DEFAULT_FAILURE_SHORT_TEXT)
  end

  def parsed_key_points
    key_points.map { |point| parse_key_point(point) }
  end

  private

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

  def parse_key_point(point)
    match = point.to_s.match(KEY_POINT_LABEL_PATTERN)
    return KeyPoint.new(label: nil, body: point) unless match

    KeyPoint.new(label: match[1], body: match[2])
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
