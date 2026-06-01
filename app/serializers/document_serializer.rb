# frozen_string_literal: true

class DocumentSerializer
  include Rails.application.routes.url_helpers

  def initialize(document)
    @document = document
  end

  def as_json(*)
    {
      id: @document.id,
      title: @document.title,
      description: @document.description,
      status: @document.status,
      created_at: @document.created_at,
      file_url: @document.file.attached? ? rails_blob_url(@document.file) : nil
    }
  end
end
