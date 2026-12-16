# frozen_string_literal: true

class ConversationContextBuilder
  MAX_HISTORY_MESSAGES = 10

  REWRITE_FAILURE_LOG = "Follow-up query rewrite failed (%<error>s); using the joined retrieval query"
  REWRITE_BLANK_LOG = "Follow-up query rewrite returned blank; using the joined retrieval query"

  Result = Struct.new(:question, :history, :retrieval_query)

  def initialize(conversation, rewriter: FollowUpQueryRewriter.new)
    @conversation = conversation
    @rewriter = rewriter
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

    rewrite_query(question, history)
  end

  def rewrite_query(question, history)
    rewritten = @rewriter.call(question, history)
    return rewritten if rewritten.present?

    Rails.logger.warn(REWRITE_BLANK_LOG)
    joined_retrieval_query(question, history)
  rescue StandardError => error
    Rails.logger.warn(format(REWRITE_FAILURE_LOG, error: error.class))
    joined_retrieval_query(question, history)
  end

  # Last 2 user turns plus the question: the fallback when rewriting fails.
  def joined_retrieval_query(question, history)
    recent = history.select { |m| m.role == "user" }.last(2).map(&:content)
    (recent + [ question ]).join(" ")
  end
end
