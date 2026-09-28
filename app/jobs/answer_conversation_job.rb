# frozen_string_literal: true

class AnswerConversationJob < ApplicationJob
  MAX_HISTORY_MESSAGES = 10

  queue_as :default

  retry_on RubyLLM::RateLimitError, attempts: 5, wait: :exponential_backoff

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?
    return unless message.pending?

    message.streaming!
    conversation = message.conversation
    finalize(message, conversation, stream_answer(conversation))
  rescue StandardError
    message&.update_columns(status: "failed")
    broadcast_failed(message&.conversation)
    raise
  end

  private

  def finalize(message, conversation, result)
    built = CitationBuilder.new(result[:content], result[:chunks]).call
    message.update!(content: built.content, status: :complete)
    message.cite!(built.citations)
    broadcast_complete(conversation, built.content)
    broadcast_replace_message(message)
  end

  def stream_answer(conversation)
    question = last_user_question(conversation)
    history = conversation_history(conversation)
    chunks = ChunkRetriever.new(conversation.user, retrieval_query(question, history)).call
    QuestionAnswerer.new(chunks, question, previous_messages: history).stream { |fragment| broadcast_fragment(conversation, fragment) }
  end

  def last_user_question(conversation)
    conversation.messages.where(role: "user").order(:created_at).last.content
  end

  def conversation_history(conversation)
    current_question_id = conversation.messages.where(role: "user").order(:created_at).last.id
    conversation.messages
      .where.not(id: current_question_id)
      .where("role = 'user' OR status = 'complete'")
      .order(:created_at)
      .last(MAX_HISTORY_MESSAGES)
  end

  def retrieval_query(question, history)
    return question if history.empty?
    recent = history.select { |m| m.role == "user" }.last(2).map(&:content)
    (recent + [ question ]).join(" ")
  end

  def broadcast_fragment(conversation, fragment)
    ActionCable.server.broadcast(stream_name(conversation), { type: "fragment", content: fragment })
  end

  def broadcast_complete(conversation, content)
    ActionCable.server.broadcast(stream_name(conversation), { type: "complete", content: content })
  end

  def broadcast_failed(conversation)
    ActionCable.server.broadcast(stream_name(conversation), { type: "failed" })
  end

  def broadcast_replace_message(message)
    Turbo::StreamsChannel.broadcast_replace_to(
      [ message.conversation, :messages ],
      target: "message_#{message.id}",
      partial: "messages/message",
      locals: { message: message.reload }
    )
  end

  def stream_name(conversation)
    "conversation_#{conversation.id}"
  end
end
