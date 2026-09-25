# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Conversations", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:token) do
    payload = { Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id, exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:headers) { { "Authorization" => "Bearer #{token}" } }

  describe "POST /api/v1/conversations" do
    context "when authenticated" do
      it "returns created" do
        post api_v1_conversations_path, headers: headers
        expect(response).to have_http_status(:created)
      end

      it "creates a conversation" do
        expect { post api_v1_conversations_path, headers: headers }
          .to change(Conversation, :count).by(1)
      end

      it "creates a conversation belonging to the current user" do
        post api_v1_conversations_path, headers: headers
        expect(Conversation.last.user).to eq(user)
      end

      it "returns id, title, and created_at" do
        post api_v1_conversations_path, headers: headers
        body = response.parsed_body
        expect(body).to include("id", "title", "created_at")
      end
    end

    context "when unauthenticated" do
      it "returns unauthorized" do
        post api_v1_conversations_path
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
