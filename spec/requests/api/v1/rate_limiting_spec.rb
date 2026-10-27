# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api rate limiting", type: :request do
  before do
    Rack::Attack.enabled = true
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
  end

  after do
    Rack::Attack.enabled = false
    Rack::Attack.cache.store = Rails.cache
  end

  describe "api/login throttle" do
    let(:non_localhost_ip) { "1.2.3.4" }
    let(:expected_error_code) { Rack::Attack::THROTTLE_ERROR_CODE }

    context "when under the limit" do
      it "allows 5 requests" do
        5.times do
          post api_v1_auth_token_path,
               params: { email: "x@example.com", password: "wrong" },
               env: { "REMOTE_ADDR" => non_localhost_ip }
          expect(response.status).not_to eq(429)
        end
      end
    end

    context "when over the limit" do
      # freeze_time ensures all requests fall in the same Rack::Attack time bucket
      # (bucket = Time.now.to_i / period); without it a CI minute-boundary causes
      # the counter to reset mid-test and the throttle never fires.
      around { |example| freeze_time { example.run } }

      before do
        5.times do
          post api_v1_auth_token_path,
               params: { email: "x@example.com", password: "wrong" },
               env: { "REMOTE_ADDR" => non_localhost_ip }
        end
      end

      it "returns 429 on the 6th request" do
        post api_v1_auth_token_path,
             params: { email: "x@example.com", password: "wrong" },
             env: { "REMOTE_ADDR" => non_localhost_ip }

        expect(response).to have_http_status(429)
      end

      it "returns a JSON error body" do
        post api_v1_auth_token_path,
             params: { email: "x@example.com", password: "wrong" },
             env: { "REMOTE_ADDR" => non_localhost_ip }

        expect(response.parsed_body.dig("error", "code")).to eq(expected_error_code)
      end
    end
  end

  describe "api/ip throttle" do
    let(:non_localhost_ip) { "1.2.3.5" }

    context "when over 60 requests per minute" do
      it "returns 429 on the 61st request" do
        60.times do
          get api_v1_documents_path,
              env: { "REMOTE_ADDR" => non_localhost_ip }
        end

        get api_v1_documents_path, env: { "REMOTE_ADDR" => non_localhost_ip }

        expect(response).to have_http_status(429)
      end
    end
  end

  describe "localhost safelist" do
    it "never throttles localhost" do
      101.times do
        post api_v1_auth_token_path,
             params: { email: "x@example.com", password: "wrong" },
             env: { "REMOTE_ADDR" => "127.0.0.1" }
        expect(response.status).not_to eq(429)
      end
    end
  end
end
