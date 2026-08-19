# frozen_string_literal: true

class CreateDocumentChunks < ActiveRecord::Migration[8.1]
  def change
    create_table :document_chunks do |t|
      t.references :document, null: false, foreign_key: true, index: true
      t.text :content, null: false
      t.vector :embedding, limit: 1536
      t.integer :position, null: false

      t.timestamps
    end
  end
end
