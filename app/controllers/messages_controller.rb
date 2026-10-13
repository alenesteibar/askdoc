# frozen_string_literal: true

class MessagesController < ApplicationController
  NO_PROCESSED_DOCUMENTS_ALERT = "You have no processed documents. Upload a document and wait for it to finish processing before asking questions."
  DAILY_QUESTION_LIMIT_ALERT = "You have reached your daily question limit. Please try again later."

  before_action :authenticate_user!
  before_action :set_conversation
  before_action :check_processed_documents, only: [ :create ]
  before_action :check_daily_question_limit, only: [ :create ]

  def create
    @message = @conversation.messages.build(role: "user", content: message_params[:content])

    if @message.save
      assistant_message = @conversation.messages.create!(role: "assistant", content: "", status: :pending)
      AnswerConversationJob.perform_later(assistant_message.id)

      redirect_to conversation_path(@conversation)
    else
      @messages = @conversation.messages.order(:created_at)
      render "conversations/show", status: :unprocessable_entity
    end
  end

  private

  def set_conversation
    @conversation = current_user.conversations.find(params[:conversation_id])
  end

  def check_processed_documents
    return if current_user.documents.processed.exists?

    flash.now[:alert] = NO_PROCESSED_DOCUMENTS_ALERT

    @messages = @conversation.messages.order(:created_at)
    render "conversations/show", status: :conflict
  end

  def check_daily_question_limit
    return unless current_user.daily_question_limit_exceeded?

    flash.now[:alert] = DAILY_QUESTION_LIMIT_ALERT

    @messages = @conversation.messages.order(:created_at)
    render "conversations/show", status: :too_many_requests
  end

  def message_params
    params.require(:message).permit(:content)
  end
end
