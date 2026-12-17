# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Documents", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:document) { create(:document, user: user) }
  let(:other_user) { create(:user) }
  let(:other_document) { create(:document, user: other_user) }
  let(:valid_params) do
    { document: { title: "My Doc", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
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
    let(:embedding_model) { "gemini-embedding-001" }
    let(:embedding_dimensions) { 1536 }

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
      let!(:document_with_chunk) do
        doc = create(:document, user: user)
        create(:document_chunk, document: doc, embedding: Array.new(1536, 0.9))
        doc
      end

      it "returns ok" do
        get user_documents_path(user), params: { query: query }
        expect(response).to have_http_status(:ok)
      end

      it "embeds the query string" do
        get user_documents_path(user), params: { query: query }
        expect(RubyLLM).to have_received(:embed).with(query, model: embedding_model, dimensions: embedding_dimensions)
      end

      it "excludes documents without chunk embeddings" do
        document_without_chunks = create(:document, user: user)
        get user_documents_path(user), params: { query: query }
        expect(response.body).not_to include(document_without_chunks.title)
      end

      it "does not include another user's documents" do
        other_user = create(:user)
        other_document = create(:document, user: other_user)
        create(:document_chunk, document: other_document, embedding: Array.new(1536, 0.9))
        get user_documents_path(user), params: { query: query }
        expect(response.body).not_to include(other_document.title)
      end

      context "when multiple documents have chunk embeddings" do
        let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }
        let!(:closer) do
          doc = create(:document, user: user)
          create(:document_chunk, document: doc, embedding: [ 1.0 ] + Array.new(1535, 0.0))
          doc
        end
        let!(:farther) do
          doc = create(:document, user: user)
          create(:document_chunk, document: doc, embedding: [ 0.0, 1.0 ] + Array.new(1534, 0.0))
          doc
        end

        it "returns results ordered by cosine distance ascending" do
          get user_documents_path(user), params: { query: query }
          titles = Nokogiri::HTML(response.body).css("tbody tr td:first-child p:first-child").map { |td| td.text.strip }
          expect(titles.index(closer.title)).to be < titles.index(farther.title)
        end
      end

      context "when one document has more chunks than the per-document limit" do
        let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }
        let!(:dominant_doc) do
          doc = create(:document, user: user)
          11.times { create(:document_chunk, document: doc, embedding: [ 1.0 ] + Array.new(1535, 0.0)) }
          doc
        end
        let!(:other_doc) do
          doc = create(:document, user: user)
          create(:document_chunk, document: doc, embedding: [ 0.5 ] + Array.new(1535, 0.0))
          doc
        end

        it "still includes the other document in results" do
          get user_documents_path(user), params: { query: query }
          titles = Nokogiri::HTML(response.body).css("tbody tr td:first-child p:first-child").map { |td| td.text.strip }
          expect(titles).to include(other_doc.title)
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

    context "when the title is blank" do
      let(:filename_title) { "Sample" }
      let(:blank_title_params) do
        { document: { title: "", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
      end

      it "redirects to the new document" do
        post user_documents_path(user), params: blank_title_params
        expect(response).to redirect_to(user_document_path(user, Document.last))
      end

      it "stores the filename title and flags it for replacement" do
        post user_documents_path(user), params: blank_title_params
        expect(Document.last).to have_attributes(title: filename_title, auto_title: true)
      end
    end

    context "when no file is attached" do
      let(:no_file_params) { { document: { title: "No file" } } }

      it "does not create a document" do
        expect { post user_documents_path(user), params: no_file_params }.not_to change(Document, :count)
      end

      it "renders unprocessable entity" do
        post user_documents_path(user), params: no_file_params
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when a file is attached" do
      let(:file_params) do
        { document: { title: "Doc", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
      end

      it "enqueues ProcessDocumentJob with the blob id" do
        post user_documents_path(user), params: file_params
        expect(ProcessDocumentJob).to have_been_enqueued.with(Document.last.id, Document.last.file.blob.id)
      end
    end

    context "when the PDF has too many pages" do
      let(:big_params) { { document: { title: "Big", file: fixture_file_upload("spec/fixtures/files/pages_101.pdf", "application/pdf") } } }

      it "does not create a document" do
        expect { post user_documents_path(user), params: big_params }.not_to change(Document, :count)
      end

      it "renders new with unprocessable entity status" do
        post user_documents_path(user), params: big_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "does not enqueue ProcessDocumentJob" do
        expect { post user_documents_path(user), params: big_params }.not_to have_enqueued_job(ProcessDocumentJob)
      end
    end

    context "when the PDF has exactly the maximum pages" do
      let(:max_params) { { document: { title: "Max", file: fixture_file_upload("spec/fixtures/files/pages_100.pdf", "application/pdf") } } }

      it "redirects to the new document" do
        post user_documents_path(user), params: max_params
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

    context "when the file has an unsupported type" do
      let(:txt_params) do
        { document: { title: "Text Doc", file: fixture_file_upload("spec/fixtures/files/sample.txt", "text/plain") } }
      end
      let(:md_params) do
        { document: { title: "MD Doc", file: fixture_file_upload("spec/fixtures/files/sample.md", "text/markdown") } }
      end

      it "does not create a document when a .txt file is uploaded" do
        expect { post user_documents_path(user), params: txt_params }.not_to change(Document, :count)
      end

      it "renders unprocessable entity when a .txt file is uploaded" do
        post user_documents_path(user), params: txt_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "does not create a document when a .md file is uploaded" do
        expect { post user_documents_path(user), params: md_params }.not_to change(Document, :count)
      end

      it "renders unprocessable entity when a .md file is uploaded" do
        post user_documents_path(user), params: md_params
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

    context "when the replacement PDF has too many pages" do
      let(:big_params) { { document: { file: fixture_file_upload("spec/fixtures/files/pages_101.pdf", "application/pdf") } } }

      it "renders edit with unprocessable entity status" do
        patch user_document_path(user, document), params: big_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "does not enqueue ProcessDocumentJob" do
        document
        expect { patch user_document_path(user, document), params: big_params }
          .not_to have_enqueued_job(ProcessDocumentJob)
      end
    end

    context "when a file is replaced" do
      let(:file_params) do
        { document: { file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
      end

      before { document.update_column(:status, "processed") }

      it "resets status to pending" do
        patch user_document_path(user, document), params: file_params
        expect(document.reload.status).to eq("pending")
      end

      it "clears the summary" do
        document.update_column(:summary, "Old summary")
        patch user_document_path(user, document), params: file_params
        expect(document.reload.summary).to be_nil
      end

      it "enqueues ProcessDocumentJob with the new blob id" do
        patch user_document_path(user, document), params: file_params
        expect(ProcessDocumentJob).to have_been_enqueued.with(document.id, document.reload.file.blob.id)
      end
    end

    context "when only the title is updated" do
      it "does not enqueue ProcessDocumentJob" do
        expect { patch user_document_path(user, document), params: { document: { title: "New title" } } }
          .not_to have_enqueued_job(ProcessDocumentJob)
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

  context "when accessing another user's documents" do
    let(:new_title) { "Hijacked" }

    it "returns not found for index" do
      get user_documents_path(other_user)
      expect(response).to have_http_status(:not_found)
    end

    it "returns not found for show" do
      get user_document_path(other_user, other_document)
      expect(response).to have_http_status(:not_found)
    end

    it "returns not found for new" do
      get new_user_document_path(other_user)
      expect(response).to have_http_status(:not_found)
    end

    it "returns not found for create" do
      post user_documents_path(other_user), params: valid_params
      expect(response).to have_http_status(:not_found)
    end

    it "does not create a document" do
      expect { post user_documents_path(other_user), params: valid_params }.not_to change(Document, :count)
    end

    it "returns not found for edit" do
      get edit_user_document_path(other_user, other_document)
      expect(response).to have_http_status(:not_found)
    end

    it "returns not found for update" do
      patch user_document_path(other_user, other_document), params: { document: { title: new_title } }
      expect(response).to have_http_status(:not_found)
    end

    it "does not update the document" do
      other_document
      expect { patch user_document_path(other_user, other_document), params: { document: { title: new_title } } }
        .not_to change { other_document.reload.title }
    end

    it "returns not found for destroy" do
      delete user_document_path(other_user, other_document)
      expect(response).to have_http_status(:not_found)
    end

    it "does not destroy the document" do
      other_document
      expect { delete user_document_path(other_user, other_document) }.not_to change(Document, :count)
    end
  end

  describe "POST /users/:user_id/documents/:id/generate_title" do
    let(:generator) { instance_double(DocumentTitleGenerator, call: generated_title) }
    let(:generated_title) { "Generated Title" }
    let(:error_message) { "Could not generate a title. Please try again." }
    let(:not_ready_message) { "The document must be processed before generating a title." }
    let(:processed_document) { create(:document, :summarized, user: user, status: "processed") }

    before { allow(DocumentTitleGenerator).to receive(:new).and_return(generator) }

    context "when the document is processed" do
      before { post generate_title_user_document_path(user, processed_document) }

      it "returns ok" do
        expect(response).to have_http_status(:ok)
      end

      it "returns the title" do
        expect(response.parsed_body["title"]).to eq(generated_title)
      end
    end

    context "when the document is pending" do
      before { post generate_title_user_document_path(user, document) }

      it "returns unprocessable content" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "returns the not ready error" do
        expect(response.parsed_body["error"]).to eq(not_ready_message)
      end
    end

    context "when the document failed" do
      let(:failed_document) { create(:document, user: user, status: "failed") }

      it "returns unprocessable content" do
        post generate_title_user_document_path(user, failed_document)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when the generator raises an LLM error" do
      before do
        allow(generator).to receive(:call).and_raise(RubyLLM::Error)
        post generate_title_user_document_path(user, processed_document)
      end

      it "returns bad gateway" do
        expect(response).to have_http_status(:bad_gateway)
      end

      it "returns the generation error" do
        expect(response.parsed_body["error"]).to eq(error_message)
      end
    end

    context "when the generator returns no title" do
      let(:generated_title) { nil }

      it "returns bad gateway" do
        post generate_title_user_document_path(user, processed_document)
        expect(response).to have_http_status(:bad_gateway)
      end
    end

    context "when the document belongs to another user" do
      let(:other_processed) { create(:document, user: other_user, status: "processed") }

      it "returns not found" do
        post generate_title_user_document_path(other_user, other_processed)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the CSRF token is invalid" do
      before do
        ActionController::Base.allow_forgery_protection = true
        post generate_title_user_document_path(user, processed_document)
      end

      after { ActionController::Base.allow_forgery_protection = false }

      it "returns unprocessable content" do
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when unauthenticated" do
      before do
        delete session_path
        post generate_title_user_document_path(user, processed_document)
      end

      it "redirects to the login page" do
        expect(response).to redirect_to(new_session_path)
      end

      it "does not call the generator" do
        expect(DocumentTitleGenerator).not_to have_received(:new)
      end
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

  context "when the CSRF token is invalid" do
    let(:new_title) { "Forged title" }

    before { ActionController::Base.allow_forgery_protection = true }
    after { ActionController::Base.allow_forgery_protection = false }

    it "returns unprocessable content" do
      patch user_document_path(user, document), params: { document: { title: new_title } }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "does not update the document" do
      expect { patch user_document_path(user, document), params: { document: { title: new_title } } }
        .not_to change { document.reload.title }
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
