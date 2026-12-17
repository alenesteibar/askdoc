# frozen_string_literal: true

FactoryBot.define do
  factory :document do
    title  { Faker::Lorem.sentence }
    status { "pending" }
    user
    file { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

    trait :without_file do
      file { nil }
    end

    trait :auto_title do
      title { "" }
    end

    trait :summarized do
      summary { "A short overview." }
      key_points { [ "First point", "Second point" ] }
      document_type { "technical manual" }
      entities { [ "Acme Corp", "Widget 2.0" ] }
    end
  end
end
