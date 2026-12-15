# frozen_string_literal: true

class AnswerConversationJob < ApplicationJob
  queue_as :default

  RETRYABLE_ERRORS = [
    RubyLLM::RateLimitError,
    RubyLLM::ConnectionError,
    RubyLLM::ServerError,
    RubyLLM::ServiceUnavailableError,
    RubyLLM::OverloadedError
  ].freeze
  RESET_EVENT_TYPE = "reset"

  retry_on(*RETRYABLE_ERRORS, attempts: 5, wait: :polynomially_longer)

  # Runs when retries are exhausted or a non-retryable error is raised.
  after_discard do |_job, _error|
    fail_message
  end

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?
    return unless message.pending?

    message.streaming!
    conversation = message.conversation
    finalize(message, conversation, stream_answer(conversation))
  rescue *RETRYABLE_ERRORS
    reset_for_retry(message)
    raise
  end

  private

  # Clears the browser's partial output and returns the message to pending so the retry passes the pending? guard.
  def reset_for_retry(message)
    ActionCable.server.broadcast(stream_name(message.conversation), { type: RESET_EVENT_TYPE })
    message.pending!
  end

  def finalize(message, conversation, result)
    built = CitationBuilder.new(result[:content], result[:chunks]).call
    message.update!(content: built.content, status: :complete)
    message.cite!(built.citations)
    broadcast_complete(conversation, built.content)
    broadcast_replace_message(message)
  end

  def stream_answer(conversation)
    context = ConversationContextBuilder.new(conversation).call
    chunks = ChunkRetriever.new(conversation.user, context.retrieval_query).call
    broadcaster = FragmentBroadcaster.new(stream_name(conversation))
    result = QuestionAnswerer.new(chunks, context.question, previous_messages: context.history).stream do |fragment|
      broadcaster.push(fragment)
    end
    broadcaster.flush
    result
  end

  def broadcast_complete(conversation, content)
    ActionCable.server.broadcast(stream_name(conversation), { type: "complete", content: content })
  end

  def broadcast_replace_message(message)
    Turbo::StreamsChannel.broadcast_replace_to(
      [ message.conversation, :messages ],
      target: "message_#{message.id}",
      partial: "messages/message",
      locals: { message: message.reload }
    )
  end

  def fail_message
    message = Message.find_by(id: arguments.first)
    return if message.nil?

    message.mark_failed!(:llm_error)
    ActionCable.server.broadcast(stream_name(message.conversation), { type: "failed" })
  end

  def stream_name(conversation)
    "conversation_#{conversation.id}"
  end
end
