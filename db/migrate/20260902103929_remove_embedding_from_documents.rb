# frozen_string_literal: true

class RemoveEmbeddingFromDocuments < ActiveRecord::Migration[8.1]
  def change
    remove_column :documents, :embedding, :vector, if_exists: true
  end
end
