# frozen_string_literal: true

class GenerateConversationTitleJob < ApplicationJob
  queue_as :default

  discard_on ActiveRecord::RecordNotFound
  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff
  retry_on StandardError, attempts: 3, wait: :exponential_backoff

  def perform(conversation_id)
    conversation = Conversation.find(conversation_id)

    content = first_user_message(conversation)
    return if content.blank?

    title = ConversationTitleGenerator.new(content).call
    return if title.blank?

    conversation.update!(title: title)
    broadcast_title(conversation, title)
  end

  private

  def first_user_message(conversation)
    conversation.messages.where(role: "user").order(:created_at).first&.content
  end

  def broadcast_title(conversation, title)
    escaped = ERB::Util.html_escape(title)
    stream = "user_#{conversation.user_id}_conversations"
    Turbo::StreamsChannel.broadcast_update_to(stream,
      target: "conversation-#{conversation.id}-sidebar-title",
      html: escaped)
    Turbo::StreamsChannel.broadcast_update_to(stream,
      target: "conversation-#{conversation.id}-header-title",
      html: escaped)
  end
end
