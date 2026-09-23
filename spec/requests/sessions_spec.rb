# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Sessions", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }

  describe "GET /session/new" do
    it "returns ok" do
      get new_session_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /session" do
    let(:valid_params) { { email: user.email, password: password } }
    let(:invalid_params) { { email: user.email, password: "wrongpassword" } }

    context "when credentials are valid" do
      it "redirects to conversations" do
        post session_path, params: valid_params
        expect(response).to redirect_to(conversations_path)
      end

      it "sets session user_id" do
        post session_path, params: valid_params
        expect(session[:user_id]).to eq(user.id)
      end

      context "when remember_me is checked" do
        let(:remember_params) { valid_params.merge(remember_me: "1") }

        it "sets a persistent cookie" do
          post session_path, params: remember_params
          expect(cookies[:user_id]).to be_present
        end
      end

      context "when remember_me is not checked" do
        it "does not set a persistent cookie" do
          post session_path, params: valid_params
          expect(cookies[:user_id]).to be_nil
        end
      end

      context "when a return_to path is stored in the session" do
        let(:return_path) { "/conversations/new" }

        it "redirects to the stored path" do
          get new_conversation_path
          post session_path, params: valid_params
          expect(response).to redirect_to(return_path)
        end

        it "clears return_to from the session after redirect" do
          get new_conversation_path
          post session_path, params: valid_params
          expect(session[:return_to]).to be_nil
        end
      end
    end

    context "when credentials are invalid" do
      it "renders new with unprocessable entity status" do
        post session_path, params: invalid_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "does not set session user_id" do
        post session_path, params: invalid_params
        expect(session[:user_id]).to be_nil
      end
    end
  end

  describe "DELETE /session" do
    before { post session_path, params: { email: user.email, password: password } }

    it "redirects to new session" do
      delete session_path
      expect(response).to redirect_to(new_session_path)
    end

    it "clears the session" do
      delete session_path
      expect(session[:user_id]).to be_nil
    end

    it "clears the remember me cookie" do
      post session_path, params: { email: user.email, password: password, remember_me: "1" }
      delete session_path
      expect(cookies[:user_id]).to be_blank
    end
  end
end
