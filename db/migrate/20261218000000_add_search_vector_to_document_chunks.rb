# frozen_string_literal: true

class AddSearchVectorToDocumentChunks < ActiveRecord::Migration[8.1]
  SEARCH_VECTOR_SQL = <<~SQL.squish
    setweight(to_tsvector('simple', translate(coalesce(chunk_context, ''), '-', ' ')), 'A') ||
    setweight(to_tsvector('simple', translate(content, '-', ' ')), 'B')
  SQL

  def change
    add_column :document_chunks, :search_vector, :virtual, type: :tsvector, as: SEARCH_VECTOR_SQL, stored: true
    add_index :document_chunks, :search_vector, using: :gin
  end
end
