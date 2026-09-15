# frozen_string_literal: true

class ConversationsController < ApplicationController
  before_action :authenticate_user!

  def show
    @conversation = current_user.conversations.find(params[:id])
    @messages = @conversation.messages.order(:created_at)
                             .includes(message_citations: { document_chunk: :document })
  end

  def create
    @conversation = current_user.conversations.create!
    redirect_to conversation_path(@conversation)
  end
end
