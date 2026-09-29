# frozen_string_literal: true

module Api
  module V1
    class MessagesController < BaseController
      before_action :set_conversation

      def index
        messages = @conversation.messages
          .includes(message_citations: { document_chunk: :document })
          .order(:created_at)

        render json: messages.map { |m| serialize(m) }
      end

      def create
        user_message = build_user_message
        first_message = first_user_message?

        return render_validation_errors(user_message) unless user_message.save

        assistant_message = create_pending_assistant_message

        AnswerConversationJob.perform_later(assistant_message.id)
        GenerateConversationTitleJob.perform_later(@conversation.id) if first_message

        render json: { user_message: serialize(user_message), assistant_message: serialize(assistant_message) },
               status: :accepted
      end

      private

      def first_user_message?
        !@conversation.messages.where(role: "user").exists?
      end

      def build_user_message
        @conversation.messages.build(role: "user", content: message_params[:content])
      end

      def create_pending_assistant_message
        @conversation.messages.create!(role: "assistant", status: :pending, content: "")
      end

      def set_conversation
        @conversation = current_api_user.conversations.find(params[:conversation_id])
      end

      def message_params
        params.require(:message).permit(:content)
      end

      def serialize(message)
        MessageSerializer.new(message).as_json
      end
    end
  end
end
