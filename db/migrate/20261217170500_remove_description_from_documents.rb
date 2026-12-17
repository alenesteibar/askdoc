# frozen_string_literal: true

class RemoveDescriptionFromDocuments < ActiveRecord::Migration[8.1]
  def change
    remove_column :documents, :description, :text
  end
end
