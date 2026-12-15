# AGENTS.md

Repository guidance for AI coding agents working on `askdoc`.

## Development environment

Everything runs in Docker Compose. Never run `bin/rails`, `bin/rspec`, or other Rails commands directly on the host. Always execute inside the running `web` container with `docker compose exec -T web ...` (or `docker compose exec web ...` interactively). Never use `docker compose run`. If services are down, start them with `docker compose up -d`. If a service's image is stale (for example `Bundler::GemNotFound` after `Gemfile.lock` changes), rebuild it with `docker compose up -d --build <service>`.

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
- **Readability:** Code should read top-down like a list of steps.
  - **Short methods:** A method does one thing. When it starts mixing steps (parsing, checking, deciding), extract each step into a small private method named after *what* it does, not *how*. An entry-point method should fit in roughly 5–7 lines.
  - **Intention-revealing names:** Name methods after what they return or check (`extract_decision`, `blocking_issues?`), not after a vague verb (`check`, `process`, `handle`) or a type (`list`, `data`). Predicates end in `?`.
  - **Consistent verb prefixes:** Inside a class, use one prefix per kind of method so the role is obvious from the name. For example, `require_*` checks a single field and `validate_*` checks a composite or the consistency between fields.
  - **Readers over raw lookups:** Wrap repeated hash or param lookups in small reader methods (`verdict` instead of `data["verdict"]` repeated across methods).
  - **Named conditions:** Extract non-trivial boolean expressions into predicate methods (`all_checks_passed?`) instead of repeating them inline.
  - **Small shared helpers:** When the same tiny pattern appears more than once (building `items[0]` labels, stripping a wrapper), extract it once and give it a name.
- **Design (SOLID and clean code):** Apply pragmatically. When a principle conflicts with simplicity, simplicity wins: every abstraction must solve a problem that exists today.
  - **Single responsibility:** One reason to change per class. Controllers handle HTTP, models own data rules, services own one business operation, jobs run one async step. If describing a class needs "and", split it.
  - **Open/closed:** For several variants of the same behaviour, use a base class with one subclass per variant chosen through a lookup hash (e.g. `Factory::OUTPUT_VALIDATORS`), not a growing `case`/`if` on a type.
  - **Liskov substitution:** A subclass works anywhere its parent does (same public methods and return types, no new exceptions). Subclasses override private hook methods, not the public API.
  - **Interface segregation:** Keep each class's public API minimal; everything else is `private`.
  - **Dependency inversion:** Collaborators that reach the outside world (HTTP/LLM clients, clocks, file system) are passed through the initializer with a sensible default, so specs can swap them instead of stubbing globals.
  - **Clean code:** Guard clauses over nested conditionals; no boolean flag arguments (write two methods); one level of abstraction per method; remove duplication on the second or third occurrence; more than 3 parameters → keyword arguments or a value object; no dead or commented-out code.
  - **YAGNI:** No extension points, options or abstractions for hypothetical needs; a single implementation does not need a base class.
- **Services:** Live in `app/services/` with role-suffix names (`DocumentSearcher`, `CitationBuilder`), file name matching the class.
- **RubyLLM:** For structured outputs (`with_schema`), read `response.parsed` (and rescue `JSON::ParserError` in case the model ignores the schema), not `response.content`.
- **ActiveJob:**
  - Name jobs `Verb + Noun + Job` (e.g. `ProcessDocumentJob`, `GenerateEmbeddingsJob`).
  - One responsibility per job; use `ActiveJob::Continuable` steps for multi-step pipelines.
  - Pass record IDs, never ActiveRecord objects.
  - Use `find_by` + early `return` if `nil` (never `find`).
  - Always declare `discard_on` and `retry_on` explicitly. Rails evaluates handlers **last-to-first**, so declare the most general handler first (e.g. `retry_on StandardError`) and more specific ones (`retry_on RubyLLM::RateLimitError`, `discard_on ...`) after it.
  - With `ActiveJob::Continuable`, `resume_errors_after_advancing` defaults to `true`, so errors raised after a step advances are retried via continuation before `retry_on`/`discard_on`; use `after_discard` for terminal failure cleanup when retries are exhausted or the job is discarded.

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

## Pull requests

- Follow the plain-language PR format in `.claude/agents/pr-writer.md`: `What was wrong`, `What changes`, `Why this way` (under 150 words combined, describing behaviour rather than files; use short bullets when a section covers more than one distinct topic), optional `Technical notes` and `Worth improving later`, and numbered `QA` steps.
- Put file lists and detailed technical artefacts in collapsed `<details>` blocks below (or assemble the body with `factory/bin/pr-body <run folder> [base]` when applicable).
- Never merge a PR automatically.

## CI & Deployment

- GitHub Actions (`.github/workflows/ci.yml`) runs Brakeman, Bundler-audit, Importmap audit, RuboCop, RSpec (against `pgvector/pgvector:pg18`), and Swagger drift check on PRs and pushes to `main`.
- Deploys to Fly.io automatically after CI passes on `main` (multi-stage `Dockerfile` running as non-root uid 1000).
