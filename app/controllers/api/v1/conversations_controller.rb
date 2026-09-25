# frozen_string_literal: true

module Api
  module V1
    class ConversationsController < BaseController
      def create
        conversation = current_api_user.conversations.create!
        render json: serialize(conversation), status: :created
      end

      private

      def serialize(conversation)
        { id: conversation.id, title: conversation.title, created_at: conversation.created_at }
      end
    end
  end
end
