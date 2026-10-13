# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "POST /api/v1/auth/token", type: :request do
  path "/api/v1/auth/token" do
    post "Obtain a JWT token" do
      tags "Authentication"
      consumes "application/json"
      produces "application/json"
      description "Exchange email and password for a 24-hour HS256 JWT bearer token."

      parameter name: :credentials, in: :body, required: true, schema: {
        "$ref" => "#/components/schemas/TokenRequest"
      }

      response "200", "token issued" do
        schema "$ref" => "#/components/schemas/TokenResponse"

        let(:user) { create(:user, password: "supersecretpassword") }
        let(:credentials) { { email: user.email, password: "supersecretpassword" } }

        run_test!
      end

      response "401", "invalid credentials" do
        schema "$ref" => "#/components/schemas/ErrorResponse"

        metadata[:response][:content] = {
          "application/json" => {
            schema: { "$ref" => "#/components/schemas/ErrorResponse" },
            examples: {
              example: { value: { error: { code: "invalid_credentials", message: "Invalid email or password" } } }
            }
          }
        }

        let(:user) { create(:user, password: "supersecretpassword") }
        let(:credentials) { { email: user.email, password: "wrongpassword" } }

        run_test!
      end
    end
  end
end
