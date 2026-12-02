# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Users", type: :request do
  let(:password) { "supersecretpassword" }
  let(:user) { create(:user, password: password) }
  let(:other_user) { create(:user) }
  let(:valid_params) do
    { user: { name: "Alice", email: "alice@example.com", password: "securepassword1", password_confirmation: "securepassword1" } }
  end
  let(:invalid_params) do
    { user: { name: "", email: "not-an-email", password: "short" } }
  end

  def log_in
    post session_path, params: { email: user.email, password: password }
  end

  describe "GET /users" do
    context "when not logged in" do
      it "redirects to sign in" do
        get users_path
        expect(response).to redirect_to(new_session_path)
      end
    end

    context "when logged in" do
      before { log_in }

      it "redirects to own documents" do
        get users_path
        expect(response).to redirect_to(user_documents_path(user))
      end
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

  context "when not logged in" do
    before { user }

    it "redirects show to sign in" do
      get user_path(user)
      expect(response).to redirect_to(new_session_path)
    end

    it "redirects edit to sign in" do
      get edit_user_path(user)
      expect(response).to redirect_to(new_session_path)
    end

    it "redirects update to sign in" do
      patch user_path(user), params: { user: { name: "Hacked" } }
      expect(response).to redirect_to(new_session_path)
    end

    it "does not update the user" do
      expect { patch user_path(user), params: { user: { name: "Hacked" } } }
        .not_to change { user.reload.name }
    end

    it "redirects destroy to sign in" do
      delete user_path(user)
      expect(response).to redirect_to(new_session_path)
    end

    it "does not destroy the user" do
      expect { delete user_path(user) }.not_to change(User, :count)
    end
  end

  context "when logged in as the owner" do
    let(:new_name) { "Updated Name" }

    before { log_in }

    describe "GET /users/:id" do
      it "returns ok" do
        get user_path(user)
        expect(response).to have_http_status(:ok)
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
        before { patch user_path(user), params: { user: { name: new_name } } }

        it "updates the user" do
          expect(user.reload.name).to eq(new_name)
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

    context "when accessing another user" do
      before { other_user }

      it "returns not found for show" do
        get user_path(other_user)
        expect(response).to have_http_status(:not_found)
      end

      it "returns not found for edit" do
        get edit_user_path(other_user)
        expect(response).to have_http_status(:not_found)
      end

      it "returns not found for update" do
        patch user_path(other_user), params: { user: { name: new_name } }
        expect(response).to have_http_status(:not_found)
      end

      it "does not update the other user" do
        expect { patch user_path(other_user), params: { user: { name: new_name } } }
          .not_to change { other_user.reload.name }
      end

      it "returns not found for destroy" do
        delete user_path(other_user)
        expect(response).to have_http_status(:not_found)
      end

      it "does not destroy the other user" do
        expect { delete user_path(other_user) }.not_to change(User, :count)
      end
    end

    context "when user is not found" do
      it "returns not found" do
        get user_path(id: 0)
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
