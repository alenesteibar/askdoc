# frozen_string_literal: true

module Api
  module V1
    class MessagesController < BaseController
      NO_PROCESSED_DOCUMENTS_CODE = "no_processed_documents"
      NO_PROCESSED_DOCUMENTS_MESSAGE = "No processed documents found. Upload and process a document before asking questions."

      DAILY_QUESTION_LIMIT_CODE = "daily_question_limit"
      DAILY_QUESTION_LIMIT_MESSAGE = "Daily question limit reached. Please try again later."

      before_action :set_conversation
      before_action :check_processed_documents, only: [ :create ]
      before_action :check_daily_question_limit, only: [ :create ]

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

      def check_processed_documents
        return if current_api_user.documents.processed.exists?

        render json: { error: { code: NO_PROCESSED_DOCUMENTS_CODE, message: NO_PROCESSED_DOCUMENTS_MESSAGE } },
               status: :conflict
      end

      def check_daily_question_limit
        return unless current_api_user.daily_question_limit_exceeded?

        render json: { error: { code: DAILY_QUESTION_LIMIT_CODE, message: DAILY_QUESTION_LIMIT_MESSAGE } },
               status: :too_many_requests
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
