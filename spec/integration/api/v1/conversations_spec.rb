# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Conversations API", type: :request do
  let(:user) { create(:user, password: "supersecretpassword") }
  let(:token) do
    payload = {
      Api::V1::BaseController::JWT_USER_ID_CLAIM => user.id,
      exp: Api::V1::AuthenticationController::TOKEN_EXPIRY.from_now.to_i
    }
    JWT.encode(payload, Rails.application.secret_key_base, Api::V1::BaseController::JWT_ALGORITHM)
  end
  let(:Authorization) { "Bearer #{token}" }

  path "/api/v1/conversations" do
    post "Create a conversation" do
      tags "Conversations"
      produces "application/json"
      security [ { bearerAuth: [] } ]
      description "Creates a new empty conversation for the current user. No request body required."

      parameter name: :Authorization, in: :header, required: true,
                schema: { type: :string }, description: "Bearer <token>"

      response "201", "conversation created" do
        schema "$ref" => "#/components/schemas/Conversation"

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
