# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Documents", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:document) { create(:document, user: user) }
  let(:valid_params) do
    { document: { title: "My Doc", description: "Some text" } }
  end
  let(:invalid_params) do
    { document: { title: "" } }
  end

  before { post session_path, params: { email: user.email, password: password } }

  describe "GET /users/:user_id/documents" do
    it "returns ok" do
      get user_documents_path(user)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /users/:user_id/documents (semantic search)" do
    let(:query) { "machine learning" }
    let(:query_vector) { Array.new(1536, 0.1) }
    let(:chunk_embedding) { Array.new(1536, 0.9) }

    before do
      allow(RubyLLM).to receive(:embed)
        .and_return(instance_double(RubyLLM::Embedding, vectors: query_vector))
    end

    context "when query is blank" do
      it "does not call RubyLLM.embed" do
        get user_documents_path(user)
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "returns ok" do
        get user_documents_path(user)
        expect(response).to have_http_status(:ok)
      end
    end

    context "when query is present" do
      let(:document_with_chunk) { create(:document, user: user) }
      let!(:matching_chunk) { create(:document_chunk, document: document_with_chunk, embedding: chunk_embedding) }

      it "returns ok" do
        get user_documents_path(user), params: { query: query }
        expect(response).to have_http_status(:ok)
      end

      it "embeds the query string" do
        get user_documents_path(user), params: { query: query }
        expect(RubyLLM).to have_received(:embed).with(query)
      end

      it "includes the matching document's title" do
        get user_documents_path(user), params: { query: query }
        expect(response.body).to include(document_with_chunk.title)
      end

      it "includes the matching chunk's content as a snippet" do
        get user_documents_path(user), params: { query: query }
        expect(response.body).to include(matching_chunk.content[0, 20])
      end

      it "excludes documents with no embedded chunks" do
        document_without_chunks = create(:document, user: user)
        get user_documents_path(user), params: { query: query }
        expect(response.body).not_to include(document_without_chunks.title)
      end

      it "does not include another user's documents" do
        other_user = create(:user)
        other_document = create(:document, user: other_user)
        get user_documents_path(user), params: { query: query }
        expect(response.body).not_to include(other_document.title)
      end

      it "does not include another user's documents via chunk join" do
        other_user = create(:user)
        other_document = create(:document, user: other_user)
        create(:document_chunk, document: other_document, embedding: chunk_embedding)
        get user_documents_path(user), params: { query: query }
        expect(response.body).not_to include(other_document.title)
      end

      context "when multiple documents have embedded chunks" do
        let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }
        let(:closer_doc) { create(:document, user: user) }
        let(:farther_doc) { create(:document, user: user) }
        let!(:closer_chunk) { create(:document_chunk, document: closer_doc, embedding: [ 1.0 ] + Array.new(1535, 0.0)) }
        let!(:farther_chunk) { create(:document_chunk, document: farther_doc, embedding: [ 0.0, 1.0 ] + Array.new(1534, 0.0)) }

        it "returns results ordered by chunk cosine distance ascending" do
          get user_documents_path(user), params: { query: query }
          expect(response.body.index(closer_doc.title)).to be < response.body.index(farther_doc.title)
        end
      end
    end

    context "when the embed call fails" do
      before { allow(RubyLLM).to receive(:embed).and_raise(RubyLLM::Error) }

      it "returns ok" do
        get user_documents_path(user), params: { query: query }
        expect(response).to have_http_status(:ok)
      end
    end
  end

  context "when not logged in" do
    it "redirects to sign in" do
      delete session_path
      get user_documents_path(user)
      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "GET /users/:user_id/documents/:id" do
    it "returns ok" do
      get user_document_path(user, document)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /users/:user_id/documents/new" do
    it "returns ok" do
      get new_user_document_path(user)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /users/:user_id/documents" do
    context "when params are valid" do
      it "creates a document" do
        expect { post user_documents_path(user), params: valid_params }.to change(Document, :count).by(1)
      end

      it "redirects to the new document" do
        post user_documents_path(user), params: valid_params
        expect(response).to redirect_to(user_document_path(user, Document.last))
      end
    end

    context "when params are invalid" do
      it "does not create a document" do
        expect { post user_documents_path(user), params: invalid_params }.not_to change(Document, :count)
      end

      it "renders new with unprocessable entity status" do
        post user_documents_path(user), params: invalid_params
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "GET /users/:user_id/documents/:id/edit" do
    it "returns ok" do
      get edit_user_document_path(user, document)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "PATCH /users/:user_id/documents/:id" do
    context "when params are valid" do
      before { patch user_document_path(user, document), params: { document: { title: "Updated Title" } } }

      it "updates the document" do
        expect(document.reload.title).to eq("Updated Title")
      end

      it "redirects to the document" do
        expect(response).to redirect_to(user_document_path(user, document))
      end
    end

    context "when params are invalid" do
      it "does not update the document" do
        expect { patch user_document_path(user, document), params: invalid_params }
          .not_to change { document.reload.title }
      end

      it "renders edit with unprocessable entity status" do
        patch user_document_path(user, document), params: invalid_params
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "DELETE /users/:user_id/documents/:id" do
    it "destroys the document" do
      document
      expect { delete user_document_path(user, document) }.to change(Document, :count).by(-1)
    end

    it "redirects to documents index" do
      delete user_document_path(user, document)
      expect(response).to redirect_to(user_documents_path(user))
    end
  end

  context "when user is not found" do
    it "returns not found" do
      get user_documents_path(user_id: 0)
      expect(response).to have_http_status(:not_found)
    end
  end

  context "when document is not found" do
    it "returns not found" do
      get user_document_path(user, id: 0)
      expect(response).to have_http_status(:not_found)
    end
  end

  context "when an unexpected error occurs" do
    before { allow_any_instance_of(DocumentsController).to receive(:index).and_raise(StandardError) }

    it "returns internal server error" do
      get user_documents_path(user)
      expect(response).to have_http_status(:internal_server_error)
    end
  end
end
