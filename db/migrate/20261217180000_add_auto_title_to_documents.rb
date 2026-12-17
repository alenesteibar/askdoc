# frozen_string_literal: true

class AddAutoTitleToDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :documents, :auto_title, :boolean, default: false, null: false
  end
end
