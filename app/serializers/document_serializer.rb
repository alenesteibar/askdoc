# frozen_string_literal: true

class DocumentSerializer
  include Rails.application.routes.url_helpers

  def initialize(document, url_options = {})
    @document = document
    @url_options = url_options
  end

  def as_json(*)
    {
      id: @document.id,
      title: @document.title,
      description: @document.description,
      status: @document.status,
      failure_reason: @document.failure_reason,
      created_at: @document.created_at,
      file_url: @document.file.attached? ? rails_blob_url(@document.file, @url_options) : nil
    }
  end
end
