# frozen_string_literal: true

class AddStatusToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :status, :string
  end
end
