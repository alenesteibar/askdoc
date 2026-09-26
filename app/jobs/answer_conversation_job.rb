# frozen_string_literal: true

class AnswerConversationJob < ApplicationJob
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
    citations, content = build_citations(result[:content], result[:chunks])
    message.update!(content: content, status: :complete)
    message.cite!(citations)
    broadcast_complete(conversation, content)
    broadcast_replace_message(message)
  end

  def build_citations(raw_content, chunks)
    all_pairs = extract_pairs(raw_content, chunks)
    renumbered = all_pairs.each_with_index.map { |(_, chunk), i| [ i + 1, chunk ] }
    [ renumbered, normalize_content(raw_content, all_pairs) ]
  end

  def extract_pairs(content, chunks)
    content.scan(/\[(\d+)\]/).flatten.map(&:to_i).uniq.filter_map do |pos|
      chunk = chunks[pos - 1]
      [ pos, chunk ] if chunk
    end
  end

  def normalize_content(content, all_pairs)
    replacements = all_pairs.each_with_index.each_with_object({}) do |((old_pos, _), i), map|
      new_pos = i + 1
      map[old_pos] = new_pos if new_pos != old_pos
    end
    return content if replacements.empty?
    content
      .gsub(/\[(\d+)\]/) { "[#{replacements.fetch($1.to_i, $1.to_i)}]" }
      .gsub(/(\[\d+\])\1+/, "\\1")
  end

  def stream_answer(conversation)
    question = last_user_question(conversation)
    chunks = ChunkRetriever.new(conversation.user, question).call
    QuestionAnswerer.new(chunks, question).stream { |fragment| broadcast_fragment(conversation, fragment) }
  end

  def last_user_question(conversation)
    conversation.messages.where(role: "user").order(:created_at).last.content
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
