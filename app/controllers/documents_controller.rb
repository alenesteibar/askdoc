# frozen_string_literal: true

class DocumentsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_user
  before_action :set_document, only: [ :show, :edit, :update, :destroy ]

  def index
    if params[:query].present?
      @query = params[:query]
      @chunks = search_documents(@query)
    else
      @documents = current_user.documents
    end
  rescue RubyLLM::Error
    @query = nil
    @documents = current_user.documents
    flash.now[:alert] = "Search is temporarily unavailable. Showing all documents."
  end

  def show
  end

  def new
    @document = @user.documents.build
  end

  def create
    @document = @user.documents.build(document_params)
    if @document.save
      redirect_to user_document_path(@user, @document), notice: "Document was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @document.update(document_params)
      redirect_to user_document_path(@user, @document), notice: "Document was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @document.destroy
    redirect_to user_documents_path(@user), status: :see_other, notice: "Document was successfully deleted."
  end

  private

  def search_documents(query)
    query_vector = RubyLLM.embed(query).vectors
    DocumentChunk
      .includes(:document)
      .where(documents: { user: current_user })
      .where.not(embedding: nil)
      .nearest_neighbors(:embedding, query_vector, distance: :cosine)
      .limit(30)
      .to_a
      .uniq(&:document_id)
      .first(10)
  end

  def set_user
    @user = User.find(params[:user_id])
  end

  def set_document
    @document = @user.documents.find(params[:id])
  end

  def document_params
    params.require(:document).permit(:title, :description, :file)
  end
end
