# frozen_string_literal: true

class ConversationContextBuilder
  MAX_HISTORY_MESSAGES = 10

  Result = Struct.new(:question, :history, :retrieval_query)

  def initialize(conversation)
    @conversation = conversation
  end

  def call
    current = @conversation.messages.where(role: "user").order(:created_at).last
    question = current.content
    history = fetch_history(current.id)
    Result.new(question, history, build_retrieval_query(question, history))
  end

  private

  def fetch_history(current_question_id)
    @conversation.messages
      .where.not(id: current_question_id)
      .where("role = 'user' OR status = 'complete'")
      .order(:created_at)
      .last(MAX_HISTORY_MESSAGES)
  end

  def build_retrieval_query(question, history)
    return question if history.empty?
    recent = history.select { |m| m.role == "user" }.last(2).map(&:content)
    (recent + [ question ]).join(" ")
  end
end
