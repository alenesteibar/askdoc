# frozen_string_literal: true

module Api
  module V1
    class DocumentsController < BaseController
      DEFAULT_PAGE_LIMIT = 25

      before_action :set_document, only: [ :show, :update, :destroy ]

      def index
        pagy, documents = pagy(current_api_user.documents, limit: DEFAULT_PAGE_LIMIT)
        render json: { data: documents.map { |d| serialize(d) }, meta: pagy_meta(pagy) }
      end

      def show
        render json: serialize(@document)
      end

      def create
        document = current_api_user.documents.build(document_params)

        if document.save
          enqueue_processing(document)
          render json: serialize(document), status: :created
        else
          render_validation_errors(document)
        end
      end

      def update
        if @document.update(document_params)
          enqueue_processing(@document) if document_params[:file].present?
          render json: serialize(@document)
        else
          render_validation_errors(@document)
        end
      end

      def destroy
        @document.destroy
        head :no_content
      end

      private

      def set_document
        @document = current_api_user.documents.find(params[:id])
      end

      def serialize(document)
        DocumentSerializer.new(document, url_options).as_json
      end

      def enqueue_processing(document)
        return unless document.file.attached?

        ProcessDocumentJob.perform_later(document.id, document.file.blob.id)
      end

      def document_params
        params.require(:document).permit(:title, :description, :file)
      end
    end
  end
end
