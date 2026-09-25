# frozen_string_literal: true

class CleanupStaleMessagesJob < ApplicationJob
  STALE_THRESHOLD_MINUTES = 10
  STALE_STATUSES = %w[pending streaming].freeze
  FAILED_STATUS = "failed"

  queue_as :default

  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform
    stale_messages.find_each do |message|
      message.update_columns(status: FAILED_STATUS, updated_at: Time.current)
      broadcast_failed(message)
    end
  end

  private

  def stale_messages
    Message
      .where(status: STALE_STATUSES)
      .where(updated_at: ..STALE_THRESHOLD_MINUTES.minutes.ago)
  end

  def broadcast_failed(message)
    ActionCable.server.broadcast(
      "conversation_#{message.conversation_id}",
      { type: FAILED_STATUS }
    )
  end
end
