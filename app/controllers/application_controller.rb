# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from StandardError, with: :render_internal_server_error
  rescue_from ActionController::InvalidAuthenticityToken, with: :render_unprocessable_content
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

  before_action :load_conversations, if: :logged_in?

  private

  def load_conversations
    @conversations = current_user.conversations.order(updated_at: :desc).limit(30)
    @documents_count = current_user.documents.count
  end

  def render_not_found
    render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
  end

  def render_unprocessable_content
    render file: Rails.public_path.join("422.html"), status: :unprocessable_content, layout: false
  end

  def render_internal_server_error(exception)
    Rails.logger.error(exception)
    render file: Rails.public_path.join("500.html"), status: :internal_server_error, layout: false
  end
end
