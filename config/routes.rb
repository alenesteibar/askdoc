# frozen_string_literal: true

Rails.application.routes.draw do
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  root "pages#home"

  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    namespace :v1 do
      post "auth/token", to: "authentication#create"
      resources :documents, only: [ :index, :show, :create, :update, :destroy ]
      resources :conversations, only: [ :create ] do
        resources :messages, only: [ :index, :create ]
      end
    end
  end

  resources :conversations, only: [ :new, :show, :create, :destroy ] do
    resources :messages, only: [ :create ]
  end

  resources :documents do
    post :suggest_title, on: :collection
    get :file, on: :member
  end

  resources :message_citations, only: [ :show ]

  resource :session, only: [ :new, :create, :destroy ]

  resources :users
end
