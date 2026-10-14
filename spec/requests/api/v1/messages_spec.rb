# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Messages", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user) }
  let(:conversation) { create(:conversation, user: user) }
  let(:other_conversation) { create(:conversation, user: other_user) }
  let(:token) do
    payload = { Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id, exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:headers) { { "Authorization" => "Bearer #{token}" } }
  let(:valid_params) { { message: { content: "What is the refund policy?" } } }
  let(:invalid_params) { { message: { content: "" } } }

  describe "GET /api/v1/conversations/:conversation_id/messages" do
    let(:expected_message_keys) { %w[id role content status failure_reason citations created_at] }

    context "when authenticated" do
      it "returns ok" do
        get api_v1_conversation_messages_path(conversation), headers: headers
        expect(response).to have_http_status(:ok)
      end

      it "returns messages with the expected keys" do
        create(:message, conversation: conversation)
        get api_v1_conversation_messages_path(conversation), headers: headers
        expect(response.parsed_body.first.keys).to match_array(expected_message_keys)
      end

      it "returns citations for messages that have them" do
        message = create(:message, :complete, conversation: conversation)
        create(:message_citation, message: message)
        get api_v1_conversation_messages_path(conversation), headers: headers
        citations = response.parsed_body.first["citations"]
        expect(citations.length).to eq(1)
      end
    end

    context "when the conversation belongs to another user" do
      it "returns not found" do
        get api_v1_conversation_messages_path(other_conversation), headers: headers
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        get api_v1_conversation_messages_path(conversation)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "POST /api/v1/conversations/:conversation_id/messages" do
    let(:expected_response_keys) { %w[user_message assistant_message] }
    let(:expected_pending_status) { "pending" }
    let(:document) { create(:document, user: user, status: :processed) }

    context "when authenticated" do
      context "when params are valid" do
        before { document }

        it "returns accepted" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response).to have_http_status(:accepted)
        end

        it "creates a user message" do
          expect { post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers }
            .to change { conversation.messages.where(role: "user").count }.by(1)
        end

        it "creates a pending assistant message" do
          expect { post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers }
            .to change { conversation.messages.where(role: "assistant", status: "pending").count }.by(1)
        end

        it "enqueues AnswerConversationJob" do
          expect { post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers }
            .to have_enqueued_job(AnswerConversationJob)
        end

        it "enqueues GenerateConversationTitleJob for the first message" do
          expect { post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers }
            .to have_enqueued_job(GenerateConversationTitleJob)
        end

        context "when the conversation already has a user message" do
          before { create(:message, conversation: conversation, role: "user") }

          it "does not enqueue GenerateConversationTitleJob" do
            expect { post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers }
              .not_to have_enqueued_job(GenerateConversationTitleJob)
          end
        end

        it "returns user_message and assistant_message" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response.parsed_body.keys).to match_array(expected_response_keys)
        end

        it "returns assistant_message with pending status" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response.parsed_body["assistant_message"]["status"]).to eq(expected_pending_status)
        end
      end

      context "when content is blank" do
        before { document }

        it "returns unprocessable content" do
          post api_v1_conversation_messages_path(conversation), params: invalid_params, headers: headers
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "does not create any messages" do
          expect { post api_v1_conversation_messages_path(conversation), params: invalid_params, headers: headers }
            .not_to change(Message, :count)
        end
      end

      context "when the conversation belongs to another user" do
        it "returns not found" do
          post api_v1_conversation_messages_path(other_conversation), params: valid_params, headers: headers
          expect(response).to have_http_status(:not_found)
        end
      end

      context "when user has no processed documents" do
        let(:expected_error_code) { Api::V1::MessagesController::NO_PROCESSED_DOCUMENTS_CODE }

        it "returns conflict" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response).to have_http_status(:conflict)
        end

        it "returns the no_processed_documents error code" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response.parsed_body.dig("error", "code")).to eq(expected_error_code)
        end

        it "does not create any messages" do
          expect {
            post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          }.not_to change(Message, :count)
        end
      end

      context "when some documents are pending but one is processed" do
        before do
          create(:document, user: user, status: :pending)
          document
        end

        it "returns accepted" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response).to have_http_status(:accepted)
        end
      end

      context "when the daily question limit is exceeded" do
        let(:expected_error_code) { Api::V1::MessagesController::DAILY_QUESTION_LIMIT_CODE }

        before do
          document
          create_list(:message, Message::DAILY_QUESTION_LIMIT, conversation: conversation, role: "user")
        end

        it "returns too many requests" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response).to have_http_status(:too_many_requests)
        end

        it "returns the daily_question_limit error code" do
          post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          expect(response.parsed_body.dig("error", "code")).to eq(expected_error_code)
        end

        it "does not create any messages" do
          expect {
            post api_v1_conversation_messages_path(conversation), params: valid_params, headers: headers
          }.not_to change(Message, :count)
        end
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        post api_v1_conversation_messages_path(conversation), params: valid_params
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
