# frozen_string_literal: true

class PagesController < ApplicationController
  skip_before_action :authenticate_user!, raise: false

  def home
    redirect_to conversations_path if logged_in?
  end
end
