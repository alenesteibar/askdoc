# frozen_string_literal: true

class AddPageNumberToDocumentChunks < ActiveRecord::Migration[8.1]
  def change
    add_column :document_chunks, :page_number, :integer
  end
end
