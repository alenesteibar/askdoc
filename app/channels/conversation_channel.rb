# frozen_string_literal: true

class ConversationChannel < ApplicationCable::Channel
  def subscribed
    conversation = current_user.conversations.find_by(id: params[:conversation_id])
    return reject unless conversation

    stream_from "conversation_#{conversation.id}"
  end
end
