# frozen_string_literal: true

class User < ApplicationRecord
  has_secure_password

  has_many :documents, dependent: :destroy
  has_many :conversations, dependent: :destroy

  validates :name, presence: true, length: { maximum: 100 }
  validates :email, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP },
                    length: { maximum: 255 }
  validates :password, length: { minimum: 12 }, allow_nil: true

  before_save { email.downcase! }
end
