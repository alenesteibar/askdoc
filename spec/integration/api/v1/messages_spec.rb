# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Messages API", type: :request do
  let(:user) { create(:user, password: "supersecretpassword") }
  let(:conversation) { create(:conversation, user: user) }
  let(:token) do
    payload = {
      Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id,
      exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i
    }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:Authorization) { "Bearer #{token}" }

  path "/api/v1/conversations/{conversation_id}/messages" do
    parameter name: :conversation_id, in: :path, required: true,
              schema: { type: :integer }, description: "Conversation ID"
    parameter name: :Authorization, in: :header, required: true,
              schema: { type: :string }, description: "Bearer <token>"

    let(:conversation_id) { conversation.id }

    get "List messages" do
      tags "Messages"
      produces "application/json"
      security [ { bearerAuth: [] } ]

      response "200", "messages returned" do
        schema type: :array, items: { "$ref" => "#/components/schemas/Message" }

        run_test!
      end

      response "404", "conversation not found" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "not_found", message: "Not found" } } }
            }
          }
        }

        let(:conversation_id) { 0 }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }

        run_test!
      end
    end

    post "Send a message" do
      tags "Messages"
      consumes "application/json"
      produces "application/json"
      security [ { bearerAuth: [] } ]
      description <<~DESC
        Creates a user message and a pending assistant message. The assistant response
        is generated asynchronously — poll GET messages or subscribe to the
        ConversationChannel WebSocket to receive the completed response.
      DESC

      parameter name: :body, in: :body, required: true, schema: {
        "$ref" => "#/components/schemas/MessageRequest"
      }

      response "202", "message accepted, processing enqueued" do
        schema "$ref" => "#/components/schemas/MessagePairResponse"

        let(:body) { { message: { content: "What is the refund policy?" } } }

        before { create(:document, user: user, status: :processed) }

        run_test!
      end

      response "409", "no processed documents" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "no_processed_documents", message: "No processed documents found. Upload and process a document before asking questions." } } }
            }
          }
        }

        let(:body) { { message: { content: "What is the refund policy?" } } }

        run_test!
      end

      response "429", "daily question limit exceeded" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "daily_question_limit", message: "Daily question limit reached. Please try again later." } } }
            }
          }
        }

        let(:body) { { message: { content: "Hello" } } }

        before do
          create(:document, user: user, status: :processed)
          create_list(:message, Message::DAILY_QUESTION_LIMIT, conversation: conversation, role: "user")
        end

        run_test!
      end

      response "422", "validation failed" do
        schema "$ref" => "#/components/schemas/ValidationErrorResponse"

        let(:body) { { message: { content: "" } } }

        before { create(:document, user: user, status: :processed) }

        run_test!
      end

      response "404", "conversation not found" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "not_found", message: "Not found" } } }
            }
          }
        }

        let(:conversation_id) { 0 }
        let(:body) { { message: { content: "Hello" } } }

        run_test!
      end

      response "401", "missing or invalid token" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        let(:Authorization) { "Bearer invalid" }
        let(:body) { { message: { content: "Hello" } } }

        run_test!
      end
    end
  end
end
