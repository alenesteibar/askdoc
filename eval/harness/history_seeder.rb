# frozen_string_literal: true

# Seeds a conversation with earlier turns straight into the DB, so multi-turn eval
# cases skip the API (deterministic, fast, no LLM cost). Messages are backdated past
# the 24h window so they never count towards Message::DAILY_QUESTION_LIMIT.
class HistorySeeder
  HISTORY_AGE = 25.hours
  TURN_SPACING = 5.seconds
  ASSISTANT_ROLE = "assistant"
  COMPLETE_STATUS = "complete"

  Result = Struct.new(:conversation, :messages)

  def initialize(user)
    @user = user
  end

  # history: array of { "role" => "user"|"assistant", "content" => "..." }
  def call(history)
    conversation = Conversation.create!(user: @user)
    messages = history.each_with_index.map { |turn, index| create_message(conversation, turn, index) }
    Result.new(conversation, messages)
  end

  private

  def create_message(conversation, turn, index)
    conversation.messages.create!(
      role: turn["role"],
      content: turn["content"],
      status: (COMPLETE_STATUS if turn["role"] == ASSISTANT_ROLE),
      created_at: HISTORY_AGE.ago + index * TURN_SPACING
    )
  end
end
