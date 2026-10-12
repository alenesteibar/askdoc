# frozen_string_literal: true

# Demo account for local development only.
# Run: docker compose run --rm web bin/rails db:seed
if Rails.env.development?
  User.find_or_create_by!(email: "test@test.com") do |user|
    user.name = "Test User"
    user.password = "password1234"
  end
end
