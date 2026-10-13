# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Web rate limiting", type: :request do
  before do
    Rack::Attack.enabled = true
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
  end

  after do
    Rack::Attack.enabled = false
    Rack::Attack.cache.store = Rails.cache
  end

  describe "web/signup throttle" do
    let(:non_localhost_ip) { "1.2.3.4" }
    let(:invalid_params) { { user: { name: "", email: "not-an-email", password: "short" } } }
    let(:expected_error_code) { Rack::Attack::THROTTLE_ERROR_CODE }

    context "when under the limit" do
      it "allows 10 requests" do
        Rack::Attack::SIGNUP_THROTTLE_LIMIT.times do
          post users_path, params: invalid_params, env: { "REMOTE_ADDR" => non_localhost_ip }
          expect(response.status).not_to eq(429)
        end
      end
    end

    context "when over the limit" do
      it "returns 429 on the 11th request" do
        Rack::Attack::SIGNUP_THROTTLE_LIMIT.times do
          post users_path, params: invalid_params, env: { "REMOTE_ADDR" => non_localhost_ip }
        end

        post users_path, params: invalid_params, env: { "REMOTE_ADDR" => non_localhost_ip }

        expect(response).to have_http_status(429)
      end

      it "returns a JSON error body" do
        (Rack::Attack::SIGNUP_THROTTLE_LIMIT + 1).times do
          post users_path, params: invalid_params, env: { "REMOTE_ADDR" => non_localhost_ip }
        end

        expect(response.parsed_body.dig("error", "code")).to eq(expected_error_code)
      end
    end

    describe "localhost safelist" do
      it "never throttles localhost" do
        (Rack::Attack::SIGNUP_THROTTLE_LIMIT + 1).times do
          post users_path, params: invalid_params, env: { "REMOTE_ADDR" => "127.0.0.1" }
          expect(response.status).not_to eq(429)
        end
      end
    end
  end
end
