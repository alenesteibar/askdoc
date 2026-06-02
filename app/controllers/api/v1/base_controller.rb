# frozen_string_literal: true

module Api
  module V1
    class BaseController < ApplicationController
      include Pagy::Method

      JWT_ALGORITHM = "HS256"
      JWT_USER_ID_CLAIM = "user_id"
      AUTHORIZATION_HEADER = "Authorization"
      UNAUTHORIZED_ERROR = "Unauthorized"
      NOT_FOUND_ERROR = "Not found"
      BAD_REQUEST_ERROR = "Bad request"
      INTERNAL_SERVER_ERROR = "Internal server error"

      protect_from_forgery with: :null_session
      wrap_parameters false

      skip_before_action :authenticate_user!, raise: false
      before_action :authenticate_api_user!

      rescue_from StandardError, with: :render_internal_server_error
      rescue_from ActionController::ParameterMissing, with: :render_bad_request
      rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
      rescue_from JWT::DecodeError, JWT::ExpiredSignature, with: :render_unauthorized

      private

      def authenticate_api_user!
        @current_api_user = User.find(decoded_token[JWT_USER_ID_CLAIM])
      rescue JWT::DecodeError, JWT::ExpiredSignature, ActiveRecord::RecordNotFound
        render_unauthorized
      end

      def decoded_token
        token = request.headers[AUTHORIZATION_HEADER]&.split(" ")&.last
        JWT.decode(token, jwt_secret, true, algorithm: JWT_ALGORITHM).first
      end

      def current_api_user
        @current_api_user
      end

      def render_not_found
        render json: { error: NOT_FOUND_ERROR }, status: :not_found
      end

      def render_unauthorized
        render json: { error: UNAUTHORIZED_ERROR }, status: :unauthorized
      end

      def render_bad_request
        render json: { error: BAD_REQUEST_ERROR }, status: :bad_request
      end

      def render_internal_server_error(exception)
        Rails.logger.error(exception)
        render json: { error: INTERNAL_SERVER_ERROR }, status: :internal_server_error
      end

      def render_validation_errors(resource)
        render json: { errors: resource.errors.full_messages }, status: :unprocessable_content
      end

      def jwt_secret
        Rails.application.secret_key_base
      end

      def pagy_meta(pagy)
        {
          page: pagy.page,
          limit: pagy.limit,
          count: pagy.count,
          pages: pagy.pages,
          from: pagy.from,
          to: pagy.to,
          previous: pagy.previous,
          next: pagy.next
        }
      end
    end
  end
end
