# frozen_string_literal: true

# Run using: docker compose exec web bin/ci

CI.run do
  step "Style: RuboCop", "bin/rubocop"

  step "Security: Brakeman", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap audit", "bin/importmap audit"

  step "Tests: Prepare DB", "env RAILS_ENV=test bin/rails db:test:prepare"
  step "Tests: RSpec", "bin/rspec"
  step "Tests: Factory", "bin/rspec factory/spec"

  step "API Docs: Swagger up to date", "ruby script/check_swagger"
end
