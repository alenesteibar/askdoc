# frozen_string_literal: true

class SessionsController < ApplicationController
  REMEMBER_ME_DURATION = 30.days

  def new
  end

  def create
    user = User.find_by(email: params[:email].to_s.downcase)
    if user&.authenticate(params[:password])
      session[:user_id] = user.id
      remember(user) if params[:remember_me] == "1"
      redirect_to session.delete(:return_to) || conversations_path
    else
      flash.now[:alert] = "Invalid email or password"
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    cookies.delete(:user_id)
    reset_session
    redirect_to new_session_path
  end

  private

  def remember(user)
    cookies.signed[:user_id] = { value: user.id, expires: REMEMBER_ME_DURATION }
  end
end
