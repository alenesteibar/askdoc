# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Authentication", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:valid_params) { { email: user.email, password: password } }
  let(:invalid_params) { { email: user.email, password: "wrongpassword" } }

  describe "POST /api/v1/auth/token" do
    context "when credentials are valid" do
      it "returns ok" do
        post api_v1_auth_token_path, params: valid_params
        expect(response).to have_http_status(:ok)
      end

      it "returns a token" do
        post api_v1_auth_token_path, params: valid_params
        expect(response.parsed_body).to have_key("token")
      end
    end

    context "when credentials are invalid" do
      it "returns unauthorized" do
        post api_v1_auth_token_path, params: invalid_params
        expect(response).to have_http_status(:unauthorized)
      end

      it "returns an error" do
        post api_v1_auth_token_path, params: invalid_params
        expect(response.parsed_body).to have_key("error")
      end
    end
  end
end
