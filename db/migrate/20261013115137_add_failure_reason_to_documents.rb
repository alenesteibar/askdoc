# frozen_string_literal: true

class AddFailureReasonToDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :documents, :failure_reason, :string
  end
end
