# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Conversations", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user, password: password) }
  let(:conversation) { create(:conversation, user: user) }

  before { post session_path, params: { email: user.email, password: password } }

  describe "GET /conversations" do
    it "returns ok" do
      get conversations_path
      expect(response).to have_http_status(:ok)
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        get conversations_path
        expect(response).to redirect_to(new_session_path)
      end
    end
  end

  describe "GET /conversations/:id" do
    context "when the user owns the conversation" do
      it "returns ok" do
        get conversation_path(conversation)
        expect(response).to have_http_status(:ok)
      end
    end

    context "when the conversation belongs to another user" do
      let(:other_conversation) { create(:conversation, user: other_user) }

      it "returns not found" do
        get conversation_path(other_conversation)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        get conversation_path(conversation)
        expect(response).to redirect_to(new_session_path)
      end
    end
  end

  describe "POST /conversations" do
    it "creates a new conversation for the current user" do
      expect {
        post conversations_path
      }.to change { user.conversations.count }.by(1)
    end

    it "redirects to the new conversation" do
      post conversations_path
      expect(response).to redirect_to(conversation_path(user.conversations.last))
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        post conversations_path
        expect(response).to redirect_to(new_session_path)
      end
    end
  end

  describe "DELETE /conversations/:id" do
    context "when the user owns the conversation" do
      it "deletes the conversation" do
        conversation
        expect {
          delete conversation_path(conversation)
        }.to change { user.conversations.count }.by(-1)
      end

      it "redirects to conversations" do
        delete conversation_path(conversation)
        expect(response).to redirect_to(conversations_path)
      end
    end

    context "when the conversation belongs to another user" do
      let(:other_conversation) { create(:conversation, user: other_user) }

      it "returns not found" do
        delete conversation_path(other_conversation)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        delete conversation_path(conversation)
        expect(response).to redirect_to(new_session_path)
      end
    end
  end
end
