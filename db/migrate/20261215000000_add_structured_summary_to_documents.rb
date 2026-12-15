# frozen_string_literal: true

class AddStructuredSummaryToDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :documents, :key_points, :text, array: true, default: [], null: false
    add_column :documents, :entities, :text, array: true, default: [], null: false
    add_column :documents, :document_type, :string
  end
end
