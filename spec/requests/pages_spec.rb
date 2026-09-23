# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pages", type: :request do
  describe "GET /" do
    context "when not logged in" do
      it "returns ok" do
        get root_path
        expect(response).to have_http_status(:ok)
      end
    end

    context "when logged in" do
      let(:user) { create(:user) }

      before { post session_path, params: { email: user.email, password: user.password } }

      it "redirects to conversations" do
        get root_path
        expect(response).to redirect_to(conversations_path)
      end
    end
  end
end
