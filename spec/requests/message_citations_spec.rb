# frozen_string_literal: true

require "rails_helper"

RSpec.describe "MessageCitations", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user, password: password) }
  let(:conversation) { create(:conversation, user: user) }
  let(:message) { create(:message, conversation: conversation, role: "assistant", status: :complete) }
  let(:document) { create(:document, user: user, status: :processed) }
  let(:chunk) { create(:document_chunk, document: document) }
  let(:citation) { create(:message_citation, message: message, document_chunk: chunk, position: 1) }

  before { post session_path, params: { email: user.email, password: password } }

  describe "GET /message_citations/:id" do
    context "when the user owns the citation" do
      it "returns ok" do
        get message_citation_path(citation)
        expect(response).to have_http_status(:ok)
      end

      context "when the chunk has a page number" do
        let(:chunk) { create(:document_chunk, document: document, page_number: 5) }

        it "returns ok" do
          get message_citation_path(citation)
          expect(response).to have_http_status(:ok)
        end
      end
    end

    context "when the citation belongs to another user" do
      let(:other_conversation) { create(:conversation, user: other_user) }
      let(:other_message) { create(:message, conversation: other_conversation, role: "assistant", status: :complete) }
      let(:other_document) { create(:document, user: other_user, status: :processed) }
      let(:other_chunk) { create(:document_chunk, document: other_document) }
      let(:other_citation) { create(:message_citation, message: other_message, document_chunk: other_chunk, position: 1) }

      it "returns not found" do
        get message_citation_path(other_citation)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the citation does not exist" do
      it "returns not found" do
        get message_citation_path(id: 0)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when not logged in" do
      before { delete session_path }

      it "redirects to sign in" do
        get message_citation_path(citation)
        expect(response).to redirect_to(new_session_path)
      end
    end
  end
end
