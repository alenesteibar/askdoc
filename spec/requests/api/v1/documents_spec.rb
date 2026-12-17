# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Documents", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user) }
  let(:document) { create(:document, user: user) }
  let(:token) do
    payload = { Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id, exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:headers) { { "Authorization" => "Bearer #{token}" } }
  let(:valid_params) { { document: { title: "My Doc", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } } }
  let(:invalid_params) { { document: { title: "" } } }

  describe "GET /api/v1/documents" do
    context "when authenticated" do
      it "returns ok" do
        get api_v1_documents_path, headers: headers
        expect(response).to have_http_status(:ok)
      end

      it "returns data and meta" do
        get api_v1_documents_path, headers: headers
        body = response.parsed_body
        expect(body).to have_key("data")
        expect(body).to have_key("meta")
      end

      it "only returns the current user's documents" do
        document
        create(:document, user: other_user)
        get api_v1_documents_path, headers: headers
        ids = response.parsed_body["data"].map { |d| d["id"] }
        expect(ids).to eq([ document.id ])
      end
    end

    context "when an unexpected error occurs" do
      before { allow_any_instance_of(Api::V1::DocumentsController).to receive(:index).and_raise(StandardError) }

      it "returns internal server error" do
        get api_v1_documents_path, headers: headers
        expect(response).to have_http_status(:internal_server_error)
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        get api_v1_documents_path
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET /api/v1/documents/:id" do
    context "when authenticated" do
      it "returns ok" do
        get api_v1_document_path(document), headers: headers
        expect(response).to have_http_status(:ok)
      end

      it "returns the document" do
        get api_v1_document_path(document), headers: headers
        expect(response.parsed_body["id"]).to eq(document.id)
      end
    end

    context "when the document belongs to another user" do
      let(:other_document) { create(:document, user: other_user) }

      it "returns not found" do
        get api_v1_document_path(other_document), headers: headers
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        get api_v1_document_path(document)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "POST /api/v1/documents" do
    context "when authenticated" do
      context "when params are valid" do
        it "creates a document" do
          expect { post api_v1_documents_path, params: valid_params, headers: headers }
            .to change(Document, :count).by(1)
        end

        it "returns created" do
          post api_v1_documents_path, params: valid_params, headers: headers
          expect(response).to have_http_status(:created)
        end
      end

      context "when the title is blank" do
        let(:filename_title) { "Sample" }
        let(:blank_title_params) do
          { document: { title: "", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
        end

        it "returns created" do
          post api_v1_documents_path, params: blank_title_params, headers: headers
          expect(response).to have_http_status(:created)
        end

        it "stores the filename title and flags it for replacement" do
          post api_v1_documents_path, params: blank_title_params, headers: headers
          expect(Document.last).to have_attributes(title: filename_title, auto_title: true)
        end
      end

      context "when no file is attached" do
        let(:no_file_params) { { document: { title: "No file" } } }
        let(:expected_error) { "File can't be blank" }

        it "does not create a document" do
          expect { post api_v1_documents_path, params: no_file_params, headers: headers }
            .not_to change(Document, :count)
        end

        it "returns unprocessable entity" do
          post api_v1_documents_path, params: no_file_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "includes the file error in the details" do
          post api_v1_documents_path, params: no_file_params, headers: headers
          expect(response.parsed_body["error"]["details"]).to include(expected_error)
        end
      end

      context "when a file is attached" do
        let(:file_params) do
          { document: { title: "Doc with file", file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
        end

        it "returns created" do
          post api_v1_documents_path, params: file_params, headers: headers
          expect(response).to have_http_status(:created)
        end

        it "returns a file_url" do
          post api_v1_documents_path, params: file_params, headers: headers
          expect(response.parsed_body["file_url"]).to be_present
        end

        it "enqueues ProcessDocumentJob with the blob id" do
          post api_v1_documents_path, params: file_params, headers: headers
          expect(ProcessDocumentJob).to have_been_enqueued.with(Document.last.id, Document.last.file.blob.id)
        end
      end

      context "when the PDF has too many pages" do
        let(:big_params) { { document: { title: "Big", file: fixture_file_upload("spec/fixtures/files/pages_101.pdf", "application/pdf") } } }
        let(:expected_error) { "File has too many pages (maximum is 100)" }

        it "does not create a document" do
          expect { post api_v1_documents_path, params: big_params, headers: headers }
            .not_to change(Document, :count)
        end

        it "returns unprocessable entity" do
          post api_v1_documents_path, params: big_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "returns the page limit error" do
          post api_v1_documents_path, params: big_params, headers: headers
          expect(response.parsed_body["error"]["details"]).to include(expected_error)
        end

        it "does not enqueue ProcessDocumentJob" do
          expect { post api_v1_documents_path, params: big_params, headers: headers }
            .not_to have_enqueued_job(ProcessDocumentJob)
        end
      end

      context "when the PDF has exactly the maximum pages" do
        let(:max_params) { { document: { title: "Max", file: fixture_file_upload("spec/fixtures/files/pages_100.pdf", "application/pdf") } } }

        it "returns created" do
          post api_v1_documents_path, params: max_params, headers: headers
          expect(response).to have_http_status(:created)
        end
      end

      context "when params are invalid" do
        it "does not create a document" do
          expect { post api_v1_documents_path, params: invalid_params, headers: headers }
            .not_to change(Document, :count)
        end

        it "returns unprocessable entity" do
          post api_v1_documents_path, params: invalid_params, headers: headers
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

        it "returns unprocessable entity for a .txt file" do
          post api_v1_documents_path, params: txt_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "does not create a document for a .txt file" do
          expect { post api_v1_documents_path, params: txt_params, headers: headers }
            .not_to change(Document, :count)
        end

        it "returns unprocessable entity for a .md file" do
          post api_v1_documents_path, params: md_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "does not create a document for a .md file" do
          expect { post api_v1_documents_path, params: md_params, headers: headers }
            .not_to change(Document, :count)
        end
      end
    end

    context "when document param is missing" do
      it "returns bad request" do
        post api_v1_documents_path, params: {}, headers: headers
        expect(response).to have_http_status(:bad_request)
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        post api_v1_documents_path, params: valid_params
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "PATCH /api/v1/documents/:id" do
    context "when authenticated" do
      context "when params are valid" do
        it "updates the document" do
          patch api_v1_document_path(document), params: { document: { title: "Updated" } }, headers: headers
          expect(document.reload.title).to eq("Updated")
        end

        it "returns ok" do
          patch api_v1_document_path(document), params: { document: { title: "Updated" } }, headers: headers
          expect(response).to have_http_status(:ok)
        end
      end

      context "when params are invalid" do
        it "does not update the document" do
          expect { patch api_v1_document_path(document), params: invalid_params, headers: headers }
            .not_to change { document.reload.title }
        end

        it "returns unprocessable entity" do
          patch api_v1_document_path(document), params: invalid_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "when the replacement PDF has too many pages" do
        let(:big_params) { { document: { file: fixture_file_upload("spec/fixtures/files/pages_101.pdf", "application/pdf") } } }

        before { document.update_column(:status, "processed") }

        it "returns unprocessable entity" do
          patch api_v1_document_path(document), params: big_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "keeps the status unchanged" do
          expect { patch api_v1_document_path(document), params: big_params, headers: headers }
            .not_to change { document.reload.status }
        end

        it "does not enqueue ProcessDocumentJob" do
          expect { patch api_v1_document_path(document), params: big_params, headers: headers }
            .not_to have_enqueued_job(ProcessDocumentJob)
        end
      end

      context "when the file is removed" do
        before { patch api_v1_document_path(document), params: { document: { file: "" } }, headers: headers }

        it "returns unprocessable entity" do
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "keeps the file attached" do
          expect(document.reload.file).to be_attached
        end
      end

      context "when a file is replaced" do
        let(:file_params) do
          { document: { file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf") } }
        end

        before { document.update_column(:status, "processed") }

        it "resets status to pending" do
          patch api_v1_document_path(document), params: file_params, headers: headers
          expect(document.reload.status).to eq("pending")
        end

        it "clears the summary" do
          document.update_column(:summary, "Old summary")
          patch api_v1_document_path(document), params: file_params, headers: headers
          expect(document.reload.summary).to be_nil
        end

        it "enqueues ProcessDocumentJob with the new blob id" do
          patch api_v1_document_path(document), params: file_params, headers: headers
          expect(ProcessDocumentJob).to have_been_enqueued.with(document.id, document.reload.file.blob.id)
        end
      end

      context "when only the title is updated" do
        it "does not enqueue ProcessDocumentJob" do
          expect { patch api_v1_document_path(document), params: { document: { title: "New title" } }, headers: headers }
            .not_to have_enqueued_job(ProcessDocumentJob)
        end
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        patch api_v1_document_path(document), params: { document: { title: "Updated" } }
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "DELETE /api/v1/documents/:id" do
    context "when authenticated" do
      it "destroys the document" do
        document
        expect { delete api_v1_document_path(document), headers: headers }
          .to change(Document, :count).by(-1)
      end

      it "returns no content" do
        delete api_v1_document_path(document), headers: headers
        expect(response).to have_http_status(:no_content)
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        delete api_v1_document_path(document)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
