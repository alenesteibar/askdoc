# frozen_string_literal: true

class AddChunkContextToDocumentChunks < ActiveRecord::Migration[8.1]
  def change
    add_column :document_chunks, :chunk_context, :text
  end
end
