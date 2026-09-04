# frozen_string_literal: true

FactoryBot.define do
  factory :message do
    conversation
    role    { "user" }
    content { Faker::Lorem.sentence }
    status  { nil }

    trait :pending do
      role    { "assistant" }
      status  { "pending" }
      content { "" }
    end

    trait :streaming do
      role    { "assistant" }
      status  { "streaming" }
      content { "" }
    end

    trait :complete do
      role   { "assistant" }
      status { "complete" }
    end

    trait :failed do
      role    { "assistant" }
      status  { "failed" }
      content { "" }
    end
  end
end
