# frozen_string_literal: true

# Shared before_action checks for controllers that create user questions.
# Including controllers must define a private render_quota_blocked(alert, status).
module QuestionQuotaChecks
  extend ActiveSupport::Concern

  NO_PROCESSED_DOCUMENTS_ALERT = "You have no processed documents. Upload a document and wait for it to finish processing before asking questions."
  DAILY_QUESTION_LIMIT_ALERT = "You have reached your daily question limit. Please try again later."

  private

  def check_processed_documents
    return if current_user.documents.processed.exists?

    render_quota_blocked(NO_PROCESSED_DOCUMENTS_ALERT, :conflict)
  end

  def check_daily_question_limit
    return unless current_user.daily_question_limit_exceeded?

    render_quota_blocked(DAILY_QUESTION_LIMIT_ALERT, :too_many_requests)
  end
end
