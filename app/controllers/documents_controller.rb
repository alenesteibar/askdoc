# frozen_string_literal: true

class DocumentsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_user
  before_action :set_document, only: [ :show, :edit, :update, :destroy ]

  def index
    if params[:query].present?
      @query = params[:query]
      @documents = DocumentSearcher.new(current_user, @query).call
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
      enqueue_processing(@document)
      redirect_to user_document_path(@user, @document), notice: "Document was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @document.update(document_params)
      enqueue_processing(@document) if document_params[:file].present?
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

  def set_user
    # Scoped to the logged-in user so other user_ids raise RecordNotFound (404)
    @user = User.where(id: current_user.id).find(params[:user_id])
  end

  def set_document
    @document = @user.documents.find(params[:id])
  end

  def enqueue_processing(document)
    return unless document.file.attached?

    ProcessDocumentJob.perform_later(document.id, document.file.blob.id)
  end

  def document_params
    params.require(:document).permit(:title, :description, :file)
  end
end
