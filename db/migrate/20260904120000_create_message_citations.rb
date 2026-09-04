# frozen_string_literal: true

class CreateMessageCitations < ActiveRecord::Migration[8.1]
  def change
    create_table :message_citations do |t|
      t.references :message, null: false, foreign_key: { on_delete: :cascade }
      t.references :document_chunk, null: false, foreign_key: { on_delete: :cascade }
      t.integer :position, null: false

      t.timestamps
    end

    add_index :message_citations, [ :message_id, :position ], unique: true
    add_index :message_citations, [ :message_id, :document_chunk_id ], unique: true
  end
end
