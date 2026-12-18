# frozen_string_literal: true

class DocumentsController < ApplicationController
  TITLE_SUGGESTION_LIMIT = 20
  TITLE_SUGGESTION_PERIOD = 1.minute
  MISSING_FILE_ERROR = "Choose a PDF file to suggest a title."
  NO_TEXT_ERROR = "Could not read any text to suggest a title."
  TITLE_SUGGESTION_ERROR = "Could not suggest a title. Please type one."

  before_action :authenticate_user!
  before_action :set_user
  before_action :set_document, only: [ :show, :edit, :update, :destroy ]
  rate_limit to: TITLE_SUGGESTION_LIMIT, within: TITLE_SUGGESTION_PERIOD, only: :suggest_title

  def index
    if params[:query].present?
      @query = params[:query]
      @documents = DocumentSearcher.new(current_user, @query).call
    else
      @documents = current_user.documents.with_attached_file.order(created_at: :desc)
    end
  rescue RubyLLM::Error
    @query = nil
    @documents = current_user.documents.with_attached_file.order(created_at: :desc)
    flash.now[:alert] = "Search is temporarily unavailable. Showing all documents."
  end

  def show
    redirect_to user_documents_path(@user) unless turbo_frame_request?
  end

  def new
    @document = @user.documents.build
  end

  def create
    @document = @user.documents.build(document_params)
    if @document.save
      @document.enqueue_processing
      redirect_to user_documents_path(@user), notice: "Document was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @document.update(document_params)
      @document.enqueue_processing if document_params[:file].present?
      return render :update, formats: :turbo_stream if inline_update?

      redirect_to user_documents_path(@user), notice: "Document was successfully updated."
    else
      return render :update, formats: :turbo_stream, status: :unprocessable_entity if inline_update?

      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @document.destroy
    redirect_to user_documents_path(@user), status: :see_other, notice: "Document was successfully deleted."
  end

  # Each call reaches the LLM, hence the rate limit above.
  def suggest_title
    pdf = uploaded_pdf
    return render_title_error(MISSING_FILE_ERROR, :bad_request) if pdf.nil?

    title = DocumentTitleSuggester.new(pdf).call
    return render_title_error(NO_TEXT_ERROR, :unprocessable_content) if title.blank?

    render json: { title: title }
  rescue RubyLLM::Error
    render_title_error(TITLE_SUGGESTION_ERROR, :bad_gateway)
  end

  private

  # PDF::Reader needs a seekable IO, so read from the upload's tempfile.
  def uploaded_pdf
    file = params[:file]
    file.tempfile if file.is_a?(ActionDispatch::Http::UploadedFile)
  end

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

  def inline_update?
    params[:inline].present? && request.format.turbo_stream?
  end

  def document_params
    params.require(:document).permit(:title, :file)
  end
end
