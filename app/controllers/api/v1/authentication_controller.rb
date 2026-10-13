# frozen_string_literal: true

module Api
  module V1
    class AuthenticationController < BaseController
      skip_before_action :authenticate_api_user!

      TOKEN_EXPIRY = 24.hours
      INVALID_CREDENTIALS_ERROR = "Invalid email or password"
      INVALID_CREDENTIALS_CODE = "invalid_credentials"

      def create
        user = find_user

        if user&.authenticate(params[:password])
          render json: { token: generate_token(user) }, status: :ok
        else
          render json: { error: { code: INVALID_CREDENTIALS_CODE, message: INVALID_CREDENTIALS_ERROR } }, status: :unauthorized
        end
      end

      private

      def find_user
        User.find_by(email: params[:email]&.downcase)
      end

      def generate_token(user)
        JWT.encode(jwt_payload(user), jwt_secret, JWT_ALGORITHM)
      end

      def jwt_payload(user)
        { JWT_USER_ID_CLAIM => user.id, exp: TOKEN_EXPIRY.from_now.to_i }
      end
    end
  end
end
