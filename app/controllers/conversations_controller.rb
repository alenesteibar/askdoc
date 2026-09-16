# frozen_string_literal: true

class ConversationsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_conversation, only: [ :show, :destroy ]

  def index
  end

  def show
    @messages = @conversation.messages.order(:created_at)
                             .includes(message_citations: { document_chunk: :document })
  end

  def create
    @conversation = current_user.conversations.create!
    redirect_to conversation_path(@conversation)
  end

  def destroy
    @conversation.destroy!
    redirect_to conversations_path
  end

  private

  def set_conversation
    @conversation = current_user.conversations.find(params[:id])
  end
end
