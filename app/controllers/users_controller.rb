# frozen_string_literal: true

class UsersController < ApplicationController
  before_action :authenticate_user!, only: [ :show, :edit, :update, :destroy ]
  before_action :set_user, only: [ :show, :edit, :update, :destroy ]

  def index
    redirect_to logged_in? ? user_documents_path(current_user) : new_session_path
  end

  def show
  end

  def new
    @user = User.new
  end

  def create
    @user = User.new(user_params)
    if @user.save
      session[:user_id] = @user.id
      redirect_to user_documents_path(@user), notice: "Welcome to AskDoc!"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @user.update(user_params)
      redirect_to @user, notice: "User was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @user.destroy
    redirect_to users_url, notice: "User was successfully deleted."
  end

  private

  def set_user
    # Scoped to the logged-in user so other ids raise RecordNotFound (404)
    @user = User.where(id: current_user.id).find(params[:id])
  end

  def user_params
    params.require(:user).permit(:name, :email, :password, :password_confirmation)
  end
end
