# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

General Rails conventions (RSpec style, ActiveJob, commit conventions, constants, private methods, linting) live in my personal rules at `~/.claude/rules/rails-conventions.md` and are not repeated here.

## Development environment

Everything runs in Docker Compose. Never run `bin/rails`, `bin/rspec`, or any other Rails command directly against the local machine. Always use `docker compose exec web ...` on the existing containers. Never use `docker compose run` and never create new containers. If the services are not running, start them first with `docker compose up -d`.

```bash
docker compose up -d                                  # start all services
docker compose exec web bin/rails db:migrate
docker compose exec web bin/rspec
```

The `.env` `DATABASE_URL` points to the `db` Docker service and will not resolve locally.

## Commands

Run all of these through `docker compose exec web ...`.

```bash
# Setup
bin/setup                  # install deps, prepare DB, start dev server
bin/setup --reset          # reset the database before setup
bin/setup --skip-server    # setup without launching the server

# Development
bin/dev                    # start dev server

# Tests
bin/rspec                  # run all specs
bin/rspec spec/models/     # run a specific directory
bin/rails db:test:prepare  # rebuild test DB if schema drifted

# Linting & Security
bin/rubocop -f github      # lint with GitHub-formatted output
bin/brakeman --no-pager    # static security analysis for Rails
bin/bundler-audit          # audit gems for known CVEs
bin/importmap audit        # audit JS dependencies
```

## Architecture

Rails 8.1 / Ruby 3.4.9 / PostgreSQL. Frontend is Hotwire (Turbo + Stimulus) with import maps and Propshaft (no Webpack/Sprockets).

**No Redis.** Background jobs, caching, and Action Cable all use database-backed Solid adapters:
- `Solid Queue` — jobs
- `Solid Cache` — caching
- `Solid Cable` — Action Cable

These have their own schema files (`db/queue_schema.rb`, `db/cache_schema.rb`, `db/cable_schema.rb`) separate from the main `db/schema.rb`.

## Testing

RSpec + FactoryBot + Faker. System tests use Capybara + Selenium. The `.rspec` file requires `spec_helper` automatically. Factories go in `spec/factories/` and model specs in `spec/models/`. The rest of the testing style is in my personal rules.

## CI

GitHub Actions (`.github/workflows/ci.yml`) runs on PRs and pushes to main: gem audit, JS audit, Brakeman, RuboCop, RSpec. Uses PostgreSQL 12 at `postgres://postgres:postgres@localhost:5432`.

## Key Model: User

`app/models/user.rb` — `has_secure_password`. Validations: name (required, ≤100 chars), email (required, unique case-insensitively, ≤255 chars, format), password (≥12 chars, required only on create). Email is downcased before save.

## Deployment

Fly.io via GitHub Actions (`.github/workflows/ci.yml` — `deploy` job). Multi-stage Dockerfile using `ruby:3.4.9-slim` + jemalloc + libvips. Production command: `./bin/rails server`. App runs as non-root uid 1000.
