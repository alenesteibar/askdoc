# frozen_string_literal: true

# Blocks question creation when the user has no processed documents or hit the daily limit.
# Including controllers must define a private render_question_blocked(alert, status).
module QuestionGuards
  extend ActiveSupport::Concern

  NO_PROCESSED_DOCUMENTS_ALERT = "You have no processed documents. Upload a document and wait for it to finish processing before asking questions."
  DAILY_QUESTION_LIMIT_ALERT = "You have reached your daily question limit. Please try again later."

  included do
    before_action :check_processed_documents, only: [ :create ]
    before_action :check_daily_question_limit, only: [ :create ]
  end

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
