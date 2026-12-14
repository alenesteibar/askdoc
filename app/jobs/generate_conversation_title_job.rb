# frozen_string_literal: true

class GenerateConversationTitleJob < ApplicationJob
  queue_as :default

  # Rails checks handlers last to first, so the most specific goes last.
  retry_on StandardError, attempts: 3, wait: :polynomially_longer do |job, _error|
    job.set_fallback_title
  end

  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :polynomially_longer do |job, _error|
    job.set_fallback_title
  end

  discard_on ActiveRecord::RecordNotFound

  def perform(conversation_id)
    conversation = Conversation.find(conversation_id)

    content = first_user_message(conversation)
    return if content.blank?

    title = ConversationTitleGenerator.new(content).call
    conversation.update!(title: title)
    broadcast_title(conversation, title)
  end

  def set_fallback_title
    conversation = Conversation.find_by(id: arguments[0])
    return if conversation.nil?

    content = first_user_message(conversation)
    return if content.blank?

    apply_fallback_title(conversation, content)
  end

  private

  def first_user_message(conversation)
    conversation.messages.where(role: "user").order(:created_at).first&.content
  end

  def apply_fallback_title(conversation, content)
    fallback = ConversationTitleGenerator.fallback(content)
    conversation.update!(title: fallback)
    broadcast_title(conversation, fallback)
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
