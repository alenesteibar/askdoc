# frozen_string_literal: true

FactoryBot.define do
  factory :message_citation do
    message
    document_chunk
    sequence(:position) { |n| n }
  end
end
