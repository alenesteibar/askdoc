# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Users", type: :request do
  let(:user) { create(:user) }
  let(:valid_params) do
    { user: { name: "Alice", email: "alice@example.com", password: "securepassword1", password_confirmation: "securepassword1" } }
  end
  let(:invalid_params) do
    { user: { name: "", email: "not-an-email", password: "short" } }
  end

  describe "GET /users" do
    context "when not logged in" do
      it "redirects to sign in" do
        get users_path
        expect(response).to redirect_to(new_session_path)
      end
    end

    context "when logged in" do
      let(:password) { "supersecretpassword" }
      let(:logged_in_user) { create(:user, password: password) }

      before { post session_path, params: { email: logged_in_user.email, password: password } }

      it "redirects to own documents" do
        get users_path
        expect(response).to redirect_to(user_documents_path(logged_in_user))
      end
    end
  end

  describe "GET /users/:id" do
    it "returns ok" do
      get user_path(user)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /users/new" do
    it "returns ok" do
      get new_user_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /users" do
    context "when params are valid" do
      it "creates a user" do
        expect { post users_path, params: valid_params }.to change(User, :count).by(1)
      end

      it "redirects to the new user's documents" do
        post users_path, params: valid_params
        expect(response).to redirect_to(user_documents_path(User.last))
      end
    end

    context "when params are invalid" do
      it "does not create a user" do
        expect { post users_path, params: invalid_params }.not_to change(User, :count)
      end

      it "renders new with unprocessable entity status" do
        post users_path, params: invalid_params
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "GET /users/:id/edit" do
    it "returns ok" do
      get edit_user_path(user)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "PATCH /users/:id" do
    context "when params are valid" do
      before { patch user_path(user), params: { user: { name: "Updated Name" } } }

      it "updates the user" do
        expect(user.reload.name).to eq("Updated Name")
      end

      it "redirects to the user" do
        expect(response).to redirect_to(user_path(user))
      end
    end

    context "when params are invalid" do
      it "does not update the user" do
        expect { patch user_path(user), params: { user: { name: "" } } }
          .not_to change { user.reload.name }
      end

      it "renders edit with unprocessable entity status" do
        patch user_path(user), params: { user: { name: "" } }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "DELETE /users/:id" do
    it "destroys the user" do
      user
      expect { delete user_path(user) }.to change(User, :count).by(-1)
    end

    it "redirects to users index" do
      delete user_path(user)
      expect(response).to redirect_to(users_path)
    end
  end

  context "when user is not found" do
    it "returns not found" do
      get user_path(id: 0)
      expect(response).to have_http_status(:not_found)
    end
  end
end
