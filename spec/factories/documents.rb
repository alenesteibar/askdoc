# frozen_string_literal: true

FactoryBot.define do
  factory :document do
    title  { Faker::Lorem.sentence }
    status { "pending" }
    user
  end
end
