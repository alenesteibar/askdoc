# frozen_string_literal: true

class AddFailureReasonToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :failure_reason, :string
  end
end
