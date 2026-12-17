# frozen_string_literal: true

class DocumentsController < ApplicationController
  TITLE_GENERATION_ERROR = "Could not generate a title. Please try again."
  TITLE_NOT_READY_ERROR = "The document must be processed before generating a title."

  before_action :authenticate_user!
  before_action :set_user
  before_action :set_document, only: [ :show, :edit, :update, :destroy, :generate_title ]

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
      @document.enqueue_processing
      redirect_to user_document_path(@user, @document), notice: "Document was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @document.update(document_params)
      @document.enqueue_processing if document_params[:file].present?
      redirect_to user_document_path(@user, @document), notice: "Document was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @document.destroy
    redirect_to user_documents_path(@user), status: :see_other, notice: "Document was successfully deleted."
  end

  def generate_title
    return render_title_error(TITLE_NOT_READY_ERROR, :unprocessable_content) unless @document.processed?

    title = DocumentTitleGenerator.new(@document).call
    return render_title_error(TITLE_GENERATION_ERROR, :bad_gateway) if title.blank?

    render json: { title: title }
  rescue RubyLLM::Error
    render_title_error(TITLE_GENERATION_ERROR, :bad_gateway)
  end

  private

  def render_title_error(message, status)
    render json: { error: message }, status: status
  end

  def set_user
    # Scoped to the logged-in user so other user_ids raise RecordNotFound (404)
    @user = User.where(id: current_user.id).find(params[:user_id])
  end

  def set_document
    @document = @user.documents.find(params[:id])
  end

  def document_params
    params.require(:document).permit(:title, :file)
  end
end
