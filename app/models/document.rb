# frozen_string_literal: true

class Document < ApplicationRecord
  belongs_to :user

  enum :status, { pending: "pending", processing: "processing", processed: "processed", failed: "failed" }

  validates :title, presence: true
  validates :status, presence: true
end
