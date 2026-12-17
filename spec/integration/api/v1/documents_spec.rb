# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Documents API", type: :request do
  let(:user) { create(:user, password: "supersecretpassword") }
  let(:token) do
    payload = {
      Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id,
      exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i
    }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:Authorization) { "Bearer #{token}" }

  path "/api/v1/documents" do
    get "List documents" do
      tags "Documents"
      produces "application/json"
      security [ { bearerAuth: [] } ]
      description "Returns the current user's documents, paginated 25 per page."

      parameter name: :Authorization, in: :header, required: true,
                schema: { type: :string }, description: "Bearer <token>"
      parameter name: :page, in: :query, required: false,
                schema: { type: :integer, default: 1 }, description: "Page number"

      response "200", "documents returned" do
        schema "$ref" => "#/components/schemas/DocumentListResponse"

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }

        run_test!
      end
    end

    post "Create a document" do
      tags "Documents"
      consumes "multipart/form-data"
      produces "application/json"
      security [ { bearerAuth: [] } ]
      description "Upload a new document. A PDF file is required (application/pdf)."

      parameter name: :Authorization, in: :header, required: true,
                schema: { type: :string }, description: "Bearer <token>"
      # rswag documents only the first formData schema, so it describes the whole body.
      parameter name: "document[title]", in: :formData, required: true,
                schema: {
                  type: :object,
                  required: %w[document],
                  properties: {
                    document: {
                      type: :object,
                      required: %w[title file],
                      properties: {
                        title: { type: :string, description: "Document title" },
                        description: { type: :string, description: "Optional description" },
                        file: { type: :string, format: :binary, description: "PDF file (application/pdf)" }
                      }
                    }
                  }
                }
      parameter name: "document[description]", in: :formData, required: false,
                schema: { type: :string }, description: "Optional description"
      parameter name: "document[file]", in: :formData, required: true,
                schema: { type: :string, format: :binary },
                description: "File attachment (application/pdf)"

      response "201", "document created" do
        schema "$ref" => "#/components/schemas/Document"

        let(:"document[title]") { "My Document" }
        let(:"document[description]") { "A helpful document" }
        let(:"document[file]") { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

        run_test!
      end

      response "422", "validation failed" do
        schema "$ref" => "#/components/schemas/ValidationErrorResponse"

        let(:"document[title]") { "" }
        let(:"document[file]") { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

        run_test!
      end

      response "422", "validation failed" do
        schema "$ref" => "#/components/schemas/ValidationErrorResponse"

        let(:"document[title]") { "My Document" }
        let(:"document[file]") { nil }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }
        let(:"document[title]") { "My Document" }
        let(:"document[file]") { nil }

        run_test!
      end
    end
  end

  path "/api/v1/documents/{id}" do
    parameter name: :id, in: :path, required: true,
              schema: { type: :integer }, description: "Document ID"
    parameter name: :Authorization, in: :header, required: true,
              schema: { type: :string }, description: "Bearer <token>"

    let(:document) { create(:document, user: user) }
    let(:id) { document.id }

    get "Get a document" do
      tags "Documents"
      produces "application/json"
      security [ { bearerAuth: [] } ]

      response "200", "document found" do
        schema "$ref" => "#/components/schemas/Document"

        run_test!
      end

      response "404", "document not found" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "not_found", message: "Not found" } } }
            }
          }
        }

        let(:id) { 0 }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }

        run_test!
      end
    end

    patch "Update a document" do
      tags "Documents"
      consumes "multipart/form-data"
      produces "application/json"
      security [ { bearerAuth: [] } ]

      parameter name: "document[title]", in: :formData, required: false,
                schema: { type: :string }, description: "Document title"
      parameter name: "document[description]", in: :formData, required: false,
                schema: { type: :string }, description: "Optional description"
      parameter name: "document[file]", in: :formData, required: false,
                schema: { type: :string, format: :binary },
                description: "File attachment (application/pdf)"

      response "200", "document updated" do
        schema "$ref" => "#/components/schemas/Document"

        let(:"document[title]") { "Updated Title" }

        run_test!
      end

      response "422", "validation failed" do
        schema "$ref" => "#/components/schemas/ValidationErrorResponse"

        let(:"document[title]") { "" }

        run_test!
      end

      response "404", "document not found" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "not_found", message: "Not found" } } }
            }
          }
        }

        let(:id) { 0 }
        let(:"document[title]") { "Updated Title" }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }
        let(:"document[title]") { "Updated Title" }

        run_test!
      end
    end

    delete "Delete a document" do
      tags "Documents"
      security [ { bearerAuth: [] } ]

      response "204", "document deleted" do
        run_test!
      end

      response "404", "document not found" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "not_found", message: "Not found" } } }
            }
          }
        }

        let(:id) { 0 }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }

        run_test!
      end
    end
  end
end
