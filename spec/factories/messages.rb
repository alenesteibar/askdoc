# frozen_string_literal: true

FactoryBot.define do
  factory :message do
    conversation
    role    { "user" }
    content { Faker::Lorem.sentence }
  end
end
