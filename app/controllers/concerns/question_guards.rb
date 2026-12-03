# frozen_string_literal: true

# Guards for controllers that accept questions. Including controllers must
# implement a private `render_question_blocked(alert, status)`.
module QuestionGuards
  extend ActiveSupport::Concern

  NO_PROCESSED_DOCUMENTS_ALERT = "You have no processed documents. Upload a document and wait for it to finish processing before asking questions."
  DAILY_QUESTION_LIMIT_ALERT = "You have reached your daily question limit. Please try again later."

  private

  def check_processed_documents
    return if current_user.documents.processed.exists?

    render_question_blocked(NO_PROCESSED_DOCUMENTS_ALERT, :conflict)
  end

  def check_daily_question_limit
    return unless current_user.daily_question_limit_exceeded?

    render_question_blocked(DAILY_QUESTION_LIMIT_ALERT, :too_many_requests)
  end
end
