# frozen_string_literal: true

class DocumentsController < ApplicationController
  CHUNK_FETCH_LIMIT = 30
  DOCUMENT_RESULT_LIMIT = 10

  before_action :authenticate_user!
  before_action :set_user
  before_action :set_document, only: [ :show, :edit, :update, :destroy ]

  def index
    if params[:query].present?
      @query = params[:query]
      @documents = search_documents(@query)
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
    best_chunks = nearest_best_chunks(query_vector)
    document_ids = best_chunks.keys.first(DOCUMENT_RESULT_LIMIT)
    return [] if document_ids.empty?
    attach_best_chunks(documents_in_order(document_ids), best_chunks)
  end

  def nearest_best_chunks(query_vector)
    DocumentChunk
      .nearest_neighbors(:embedding, query_vector, distance: :cosine)
      .where(document: current_user.documents)
      .where.not(embedding: nil)
      .limit(CHUNK_FETCH_LIMIT)
      .each_with_object({}) { |chunk, map| map[chunk.document_id] ||= chunk }
  end

  def attach_best_chunks(documents, best_chunks)
    documents.each { |doc| doc.best_chunk = best_chunks[doc.id] }
  end

  def documents_in_order(document_ids)
    docs = current_user.documents.where(id: document_ids).index_by(&:id)
    document_ids.filter_map { |id| docs[id] }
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
