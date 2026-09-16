# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Messages", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user, password: password) }
  let(:conversation) { create(:conversation, user: user) }
  let(:valid_params) { { message: { content: "What is the remote work policy?" } } }
  let(:invalid_params) { { message: { content: "" } } }

  before { post session_path, params: { email: user.email, password: password } }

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

      it "sets the conversation title from the first message" do
        post conversation_messages_path(conversation), params: valid_params
        expect(conversation.reload.title).to eq("What is the remote work policy?")
      end

      context "when the conversation already has a title" do
        let(:expected_title) { "Existing title" }

        before { conversation.update!(title: expected_title) }

        it "does not overwrite the title" do
          post conversation_messages_path(conversation), params: valid_params
          expect(conversation.reload.title).to eq(expected_title)
        end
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

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        post conversation_messages_path(conversation), params: valid_params
        expect(response).to redirect_to(new_session_path)
      end
    end
  end
end
