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

  def initials
    parts = name.to_s.strip.split(/\s+/)
    return "#{parts.first[0]}#{parts.last[0]}".upcase if parts.length >= 2
    return parts.first[0, 2].upcase if parts.length == 1

    email.to_s[0]&.upcase || "?"
  end

  def daily_question_count
    Message.joins(:conversation)
           .where(conversations: { user_id: id }, "messages.role": "user")
           .where("messages.created_at": 24.hours.ago..)
           .count
  end

  def daily_question_limit_exceeded?
    daily_question_count >= Message::DAILY_QUESTION_LIMIT
  end
end
