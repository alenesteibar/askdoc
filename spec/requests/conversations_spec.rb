# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Conversations", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user, password: password) }
  let(:conversation) { create(:conversation, user: user) }
  let!(:document) { create(:document, user: user, status: :processed) }
  let(:valid_params) { { message: { content: "What is the remote work policy?" } } }
  let(:invalid_params) { { message: { content: "" } } }

  before { post session_path, params: { email: user.email, password: password } }

  describe "GET /conversations/new" do
    it "returns ok" do
      get new_conversation_path
      expect(response).to have_http_status(:ok)
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        get new_conversation_path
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
    context "with a message" do
      it "creates a conversation with a nil title" do
        expect {
          post conversations_path, params: valid_params
        }.to change { user.conversations.count }.by(1)
        expect(user.conversations.last.title).to be_nil
      end

      it "creates the first user message" do
        post conversations_path, params: valid_params
        expect(user.conversations.last.messages.where(role: "user").count).to eq(1)
      end

      it "enqueues AnswerConversationJob" do
        expect {
          post conversations_path, params: valid_params
        }.to have_enqueued_job(AnswerConversationJob)
      end

      it "enqueues GenerateConversationTitleJob" do
        expect {
          post conversations_path, params: valid_params
        }.to have_enqueued_job(GenerateConversationTitleJob)
      end

      it "redirects to the new conversation" do
        post conversations_path, params: valid_params
        expect(response).to redirect_to(conversation_path(user.conversations.last))
      end
    end

    context "with blank content" do
      it "does not create a conversation" do
        expect {
          post conversations_path, params: invalid_params
        }.not_to change { user.conversations.count }
      end

      it "returns unprocessable entity" do
        post conversations_path, params: invalid_params
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "when user has no processed documents" do
      let(:document) { create(:document, user: user, status: :pending) }

      it "returns conflict" do
        post conversations_path, params: valid_params
        expect(response).to have_http_status(:conflict)
      end

      it "does not create a conversation" do
        expect { post conversations_path, params: valid_params }.not_to change { Conversation.count }
      end

      it "does not create a message" do
        expect { post conversations_path, params: valid_params }.not_to change { Message.count }
      end

      it "does not enqueue AnswerConversationJob" do
        expect { post conversations_path, params: valid_params }.not_to have_enqueued_job(AnswerConversationJob)
      end

      it "does not enqueue GenerateConversationTitleJob" do
        expect { post conversations_path, params: valid_params }.not_to have_enqueued_job(GenerateConversationTitleJob)
      end
    end

    context "when some documents are pending but one is processed" do
      before { create(:document, user: user, status: :pending) }

      it "redirects to the new conversation" do
        post conversations_path, params: valid_params
        expect(response).to redirect_to(conversation_path(user.conversations.last))
      end
    end

    context "when the daily question limit is exceeded" do
      before { create_list(:message, Message::DAILY_QUESTION_LIMIT, conversation: conversation, role: "user") }

      it "returns too many requests" do
        post conversations_path, params: valid_params
        expect(response).to have_http_status(:too_many_requests)
      end

      it "does not create a conversation" do
        expect { post conversations_path, params: valid_params }.not_to change { Conversation.count }
      end

      it "does not create a message" do
        expect { post conversations_path, params: valid_params }.not_to change { Message.count }
      end

      it "does not enqueue AnswerConversationJob" do
        expect { post conversations_path, params: valid_params }.not_to have_enqueued_job(AnswerConversationJob)
      end

      it "does not enqueue GenerateConversationTitleJob" do
        expect { post conversations_path, params: valid_params }.not_to have_enqueued_job(GenerateConversationTitleJob)
      end
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        post conversations_path, params: valid_params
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

      it "redirects to documents when no referer is present" do
        delete conversation_path(conversation)
        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(documents_path)
      end

      context "when deleting from the conversation's own page" do
        let(:headers) { { "HTTP_REFERER" => conversation_url(conversation) } }

        it "redirects to documents" do
          delete conversation_path(conversation), headers: headers
          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(documents_path)
        end
      end

      context "when deleting from another conversation's page" do
        let(:another_conversation) { create(:conversation, user: user) }
        let(:referer) { conversation_url(another_conversation) }
        let(:headers) { { "HTTP_REFERER" => referer } }

        it "stays on the other conversation" do
          delete conversation_path(conversation), headers: headers
          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(referer)
        end
      end

      context "when deleting from another page" do
        let(:referer) { documents_url(query: "policy") }
        let(:headers) { { "HTTP_REFERER" => referer } }

        it "stays on that page" do
          delete conversation_path(conversation), headers: headers
          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(referer)
        end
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
