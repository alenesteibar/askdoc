# AGENTS.md

Repository guidance for AI coding agents working on `askdoc`.

## Development environment

Everything runs in Docker Compose. Never run `bin/rails`, `bin/rspec`, or other Rails commands directly on the host. Always execute inside the running `web` container with `docker compose exec -T web ...` (or `docker compose exec web ...` interactively). Never use `docker compose run` and never create new containers. If services are down, start them with `docker compose up -d`.

The `.env` `DATABASE_URL` points to the `db` Docker service (without a database name, e.g. `postgres://postgres:password@db`) so `config/database.yml` selects `askdoc_development` or `askdoc_test` automatically.

## Commands

Run all commands through `docker compose exec -T web ...`:

```bash
# Full verification gate (RuboCop, Brakeman, Bundler-audit, Importmap audit, db:test:prepare, RSpec, Swagger)
bin/ci

# Tests
bin/rspec                                       # run full suite
bin/rspec spec/models/user_spec.rb              # run a single spec
env RAILS_ENV=test bin/rails db:test:prepare    # rebuild test DB if schema drifted

# Database & API docs
bin/rails db:migrate
env RAILS_ENV=test bin/rails rswag:specs:swaggerize

# Linting & security
bin/rubocop
bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error
bin/bundler-audit
bin/importmap audit
```

## Architecture

- **Stack:** Rails 8.1 / Ruby 3.4.13 / PostgreSQL 18 (`pgvector`). Frontend uses Hotwire (Turbo + Stimulus), Importmap, Tailwind CSS, and Propshaft.
- **No Redis:** Background jobs, caching, and Action Cable use database-backed Solid adapters (`Solid Queue`, `Solid Cache`, `Solid Cable`), each with its own schema file (`db/queue_schema.rb`, `db/cache_schema.rb`, `db/cable_schema.rb`) separate from `db/schema.rb`.
- **Core domain:** `User`, `Document`, `DocumentChunk`, `Conversation`, `Message`, `MessageCitation`. RAG pipeline services live in `app/services/` and async processing jobs in `app/jobs/`.
- **API:** JSON API under `/api/v1` documented with `rswag` in `swagger/v1/swagger.yaml`. Any API spec change must keep `swagger/v1/swagger.yaml` in sync (checked by `bin/ci`).

## Code conventions

- **Simplicity:** Prefer plain, idiomatic Rails over clever abstractions. Keep comments brief (1–2 lines) and only where non-obvious.
- **Linting:** Follow `rubocop-rails-omakase` with no project-level overrides. Never pad `=` signs with extra spaces to align neighbouring assignments.
- **Constants:** Extract magic strings and numbers (headers, error messages, limits, algorithm/claim names) into named constants in the owning class (or base class if shared).
- **Private methods:** Extract distinct sub-steps into small private methods named after *what* they do, not *how*.
- **Services:** Live in `app/services/` with role-suffix names (`DocumentSearcher`, `CitationBuilder`), file name matching the class.
- **ActiveJob:**
  - Name jobs `Verb + Noun + Job` (e.g. `ChunkDocumentJob`, `SummarizeDocumentJob`).
  - One responsibility per job; chain jobs for multi-step pipelines.
  - Pass record IDs, never ActiveRecord objects.
  - Use `find_by` + early `return` if `nil` (never `find`).
  - Always declare `discard_on` and `retry_on` explicitly.

## Testing (RSpec)

RSpec + FactoryBot + Faker (+ Capybara/Selenium for system specs). `.rspec` auto-requires `spec_helper`.

- Every new model must include a factory in `spec/factories/` and a model spec in `spec/models/`.
- Nest `describe` by method or concern, and `context` by condition starting with `"when"` or `"given"`.
- Order inside a `describe`/`context` block: `subject` first (followed by a blank line), then `let`, then `before`, then examples.
- Use `let`/`let!` instead of instance variables; use `subject` only for the main object under test.
- Prefer `build` over `create` when DB persistence isn't needed; use factory traits over inline variants; share repeated behavior via `spec/support/shared_examples/`.
- Define `subject` once using a `let` for the varying attribute and override only that `let` in nested contexts. Extract repeated `before` blocks to the enclosing `describe`.
- Put expected strings/values (e.g. error messages) in `let` variables rather than inlining them in assertions. Prefer `change { }.by()`, `have_attributes`, `include`, and `be_a`.
- **Request specs:** Assert status codes, redirects, and DB changes (never HTML body content); keep `valid_params`/`invalid_params` aligned with strong parameters.
- **Job specs:** Assert enqueuing with `have_enqueued_job` in request specs; test job logic directly with `JobClass.new.perform(id)`.
- Run the modified spec(s) immediately, and run `docker compose exec -T web bin/ci` before finishing.

## CI & Deployment

- GitHub Actions (`.github/workflows/ci.yml`) runs Brakeman, Bundler-audit, Importmap audit, RuboCop, RSpec (against `pgvector/pgvector:pg18`), and Swagger drift check on PRs and pushes to `main`.
- Deploys to Fly.io automatically after CI passes on `main` (multi-stage `Dockerfile` running as non-root uid 1000).
