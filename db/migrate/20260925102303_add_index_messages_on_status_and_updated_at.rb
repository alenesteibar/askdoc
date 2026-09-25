# frozen_string_literal: true

class AddIndexMessagesOnStatusAndUpdatedAt < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :messages, %i[status updated_at],
              name: "index_messages_on_status_and_updated_at",
              algorithm: :concurrently
  end
end
