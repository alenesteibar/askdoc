# frozen_string_literal: true

FactoryBot.define do
  factory :document_chunk do
    document
    content { Faker::Lorem.paragraph }
    sequence(:position) { |n| n }
  end
end
