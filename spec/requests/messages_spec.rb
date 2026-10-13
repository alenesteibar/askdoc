# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Messages", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user, password: password) }
  let(:conversation) { create(:conversation, user: user) }
  let(:valid_params) { { message: { content: "What is the remote work policy?" } } }
  let(:invalid_params) { { message: { content: "" } } }
  let(:document) { create(:document, user: user, status: :processed) }

  before do
    post session_path, params: { email: user.email, password: password }
    document
  end

  describe "POST /conversations/:conversation_id/messages" do
    context "with valid params" do
      it "creates a user message with the submitted content" do
        post conversation_messages_path(conversation), params: valid_params
        expect(conversation.messages.where(role: "user").last.content).to eq("What is the remote work policy?")
      end

      it "creates a pending assistant message" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.to change { conversation.messages.where(role: "assistant", status: "pending").count }.by(1)
      end

      it "enqueues AnswerConversationJob for the assistant message" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.to have_enqueued_job(AnswerConversationJob)
      end

      it "redirects to the conversation" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to redirect_to(conversation_path(conversation))
      end
    end

    context "with blank content" do
      it "does not create any messages" do
        expect {
          post conversation_messages_path(conversation), params: invalid_params
        }.not_to change { conversation.messages.count }
      end

      it "does not enqueue AnswerConversationJob" do
        expect {
          post conversation_messages_path(conversation), params: invalid_params
        }.not_to have_enqueued_job(AnswerConversationJob)
      end

      it "returns unprocessable entity" do
        post conversation_messages_path(conversation), params: invalid_params
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "when the conversation belongs to another user" do
      let(:other_conversation) { create(:conversation, user: other_user) }

      it "returns not found" do
        post conversation_messages_path(other_conversation), params: valid_params
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user has no processed documents" do
      let(:document) { create(:document, user: user, status: :pending) }

      it "returns conflict" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to have_http_status(:conflict)
      end

      it "does not create any messages" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.not_to change(Message, :count)
      end

      it "does not enqueue AnswerConversationJob" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.not_to have_enqueued_job(AnswerConversationJob)
      end
    end

    context "when some documents are pending but one is processed" do
      before { create(:document, user: user, status: :pending) }

      it "redirects to the conversation" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to redirect_to(conversation_path(conversation))
      end
    end

    context "when the daily question limit is exceeded" do
      before do
        create_list(:message, Message::DAILY_QUESTION_LIMIT, conversation: conversation, role: "user")
      end

      it "returns too many requests" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to have_http_status(:too_many_requests)
      end

      it "does not create any messages" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.not_to change(Message, :count)
      end

      it "does not enqueue AnswerConversationJob" do
        expect {
          post conversation_messages_path(conversation), params: valid_params
        }.not_to have_enqueued_job(AnswerConversationJob)
      end
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to redirect_to(new_session_path)
      end
    end
  end
end
