# frozen_string_literal: true

class ConversationsController < ApplicationController
  before_action :authenticate_user!

  include QuestionGuards

  before_action :set_conversation, only: [ :show, :destroy ]

  def new
  end

  def show
    @messages = @conversation.messages.order(:created_at)
                             .includes(message_citations: { document_chunk: :document })
  end

  def create
    content = message_params[:content].to_s.strip
    return render :new, status: :unprocessable_entity if content.blank?

    @conversation = current_user.conversations.create!
    @conversation.messages.create!(role: "user", content: content)
    assistant_message = @conversation.messages.create!(role: "assistant", content: "", status: :pending)
    AnswerConversationJob.perform_later(assistant_message.id)
    GenerateConversationTitleJob.perform_later(@conversation.id)
    redirect_to conversation_path(@conversation)
  end

  def destroy
    @conversation.destroy!
    if viewing_deleted_conversation?
      redirect_to documents_path, status: :see_other
    else
      redirect_back_or_to documents_path, status: :see_other
    end
  end

  private

  def viewing_deleted_conversation?
    return false if request.referer.blank?

    URI.parse(request.referer).path.chomp("/") == conversation_path(@conversation)
  rescue URI::InvalidURIError
    false
  end

  def set_conversation
    @conversation = current_user.conversations.find(params[:id])
  end

  def render_question_blocked(alert, status)
    flash.now[:alert] = alert
    render :new, status: status
  end

  def message_params
    params.require(:message).permit(:content)
  end
end
