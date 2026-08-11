# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Development environment

Everything runs in Docker Compose. Never run `bin/rails`, `bin/rspec`, or any other Rails command directly against the local machine — always use `docker compose run --rm`:

```bash
docker compose up -d                                           # start all services
docker compose run --rm web bin/rails db:migrate
docker compose run --rm web bin/rspec
```

The `.env` `DATABASE_URL` points to the `db` Docker service and will not resolve locally.

## Commands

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

RSpec + FactoryBot + Faker. System tests use Capybara + Selenium. The `.rspec` file requires `spec_helper` automatically. Write factories in `spec/factories/` and model specs in `spec/models/`.

**Every new model must be accompanied by a factory in `spec/factories/` and a model spec in `spec/models/` in the same commit. Never generate a model without its specs.**

## RSpec style
- After modifying any spec file, run it with `bundle exec rspec <path>` and fix
  any failures before finishing

### Structure

- Nest `describe` blocks by method or concern, `context` blocks by condition
- Context descriptions start with "when" or "given"
- Order within a describe/context block: `subject` first, then `let`, then `before`, then examples
- Always add a blank line after `subject`

### `let` and `subject`

- Use `let` and `let!` instead of instance variables
- Use `subject` only for the main object under test
- Reuse `let` definitions across examples — never repeat setup inline
- Don't define a `let` at the top level if every context overrides it
- When testing variations of a single attribute, define `subject` once using a `let`
  for that attribute, and override only the `let` in each context:

  ```ruby
  subject(:user) { build(:user, email: email) }
  let(:email) { "valid@example.com" }

  context "when email is nil" do
    let(:email) { nil }
    ...
  end
  ```

### Factories and setup

- Never call `create` when `build` is enough — avoids hitting the DB
- Factory traits over creating variants inline
- `before` blocks only for setup, never for assertions
- Use `shared_examples` for repeated behavior across models; keep them in `spec/support/shared_examples/`
- When multiple contexts repeat the same `before` block with minor variations, extract it to the
  enclosing `describe` and use `let` for the parts that vary across contexts:

  ```ruby
  describe "content type" do
    let(:content_type) { "text/plain" }
    let(:filename) { "doc.txt" }

    before { document.file.attach(io: StringIO.new("hello"), filename: filename, content_type: content_type) }

    context "when content type is text/plain" do
      it { is_expected.to be_valid }
    end

    context "when content type is not allowed" do
      let(:content_type) { "application/pdf" }
      let(:filename) { "doc.pdf" }

      it "is invalid" do ...
      end
    end
  end
  ```

### Expectations and matchers

- Put expected values (error messages, result strings, etc.) used in assertions into `let` variables — never inline them. For example, use `let(:expected_error) { "can't be blank" }` and `include(expected_error)`, not `include("can't be blank")`
- One expectation per example when possible
- Prefer `change { }.by()` over before/after assertions for mutations
- Use `have_attributes` instead of multiple `eq` expectations on the same object
- Use `include` matcher for partial matches on arrays/strings
- Use `be_a` over `eq ClassName`
- A failing test must tell you exactly what broke and why —
  if you need to read the implementation to understand the failure, the test is too vague

### Request specs

- Test status codes, redirects, and database changes — never HTML body content
- `valid_params` and `invalid_params` must match exactly what strong parameters permit
- Call `let` objects explicitly before requests that need them to exist in the DB (let is lazy)

## ActiveJob

- Name jobs as: Verb + Noun + Job (e.g. DocumentProcessorJob, GenerateEmbeddingsJob)
- One job, one responsibility — chain jobs for multi-step processing
- Always pass IDs, never objects: `perform_later(@document.id)`
- Always use `find_by` + return early if nil — never `find` (raises exception)
- Always declare `discard_on` and `retry_on` explicitly:
  ```ruby
  discard_on ActiveRecord::RecordNotFound
  retry_on StandardError, attempts: 3, wait: :exponential_backoff
  ```
- After modifying any job file, run its spec with `bundle exec rspec <path>`

### Testing
- Test enqueuing in request/controller specs with `have_enqueued_job`
- Test job logic directly with `JobClass.new.perform(id)`
- Never test side effects through the controller — test the job in isolation

## Commit conventions

- Keep commits small and focused — one logical change per commit
- Always commit tests together with the code they cover; never commit code without its tests
- Order commits so each one leaves the codebase working — a commit that adds a controller
  before its views exist is broken. Add dependencies first (views, models) then the code
  that depends on them (controller, jobs), with tests in the same commit as that code
- Run the relevant specs before committing to confirm nothing is broken
- Never create a separate commit just to refactor or clean up code you wrote in the previous
  commit — fold it in. A "fix typo", "extract method", or "small refactor" commit right after
  the original is noise. Get it right in the same commit

## Constants

Extract magic strings and magic numbers into named constants. This applies to things like
algorithm identifiers (`"HS256"`), JWT claim keys (`"user_id"`), error messages
(`"Invalid email or password"`), throttle limits, and any other value whose meaning is not
immediately obvious from context. Place constants in the class or module where they are
primarily used; if shared across classes, define them in the base class so subclasses
inherit them.

## Private methods

Extract logic into small, named private methods when the action and the implementation
detail are distinct things. A `create` action that calls `find_user` and `generate_token`
is readable on its own; one that inlines `User.find_by(email: params[:email]&.downcase)`
and `JWT.encode(...)` is not. Name methods after what they do, not how they do it.

## Linting

RuboCop inherits from `rubocop-rails-omakase` with no project-level overrides — follow that style guide.

Never pad assignments with extra spaces to align `=` signs across lines. Use a single space
on each side of `=` regardless of neighbouring assignments:

```ruby
# good
JWT_ALGORITHM = "HS256"
JWT_USER_ID_CLAIM = "user_id"

# bad
JWT_ALGORITHM     = "HS256"
JWT_USER_ID_CLAIM = "user_id"
```

## CI

GitHub Actions (`.github/workflows/ci.yml`) runs on PRs and pushes to main: gem audit, JS audit, Brakeman, RuboCop, RSpec. Uses PostgreSQL 12 at `postgres://postgres:postgres@localhost:5432`.

## Key Model: User

`app/models/user.rb` — `has_secure_password`. Validations: name (required, ≤100 chars), email (required, unique case-insensitively, ≤255 chars, format), password (≥12 chars, required only on create). Email is downcased before save.

## Deployment

Kamal for container orchestration. Multi-stage Dockerfile using `ruby:3.4.9-slim` + jemalloc + libvips. Production command: `./bin/thrust ./bin/rails server` (Thruster for HTTP caching/compression). App runs as non-root uid 1000.
