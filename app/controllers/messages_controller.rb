# frozen_string_literal: true

class MessagesController < ApplicationController
  include QuestionQuotaChecks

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

  def render_quota_blocked(alert, status)
    flash.now[:alert] = alert
    @messages = @conversation.messages.order(:created_at)
    render "conversations/show", status: status
  end

  def message_params
    params.require(:message).permit(:content)
  end
end
