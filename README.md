# AskDoc

A web application and REST API for asking questions about your own documents. Upload a file, ask a question, and get an answer grounded exclusively in your documents — with source passages cited alongside each answer.

**[Live app](https://askdoc.alenesteibar.com)** · **[API docs](https://askdoc.alenesteibar.com/api-docs)** · [![CI](https://github.com/alenesteibar/askdoc/actions/workflows/ci.yml/badge.svg)](https://github.com/alenesteibar/askdoc/actions/workflows/ci.yml)

[Architecture](#architecture) · [Design decisions](#design-decisions) · [API docs](https://askdoc.alenesteibar.com/api-docs) · [Getting started](#getting-started)

<!-- TODO: add screenshot -->

---

## Contents

1. [Features](#features)
2. [Tech stack](#tech-stack)
3. [Architecture](#architecture)
4. [Design decisions](#design-decisions)
5. [Getting started](#getting-started)
6. [API](#api)
7. [Testing & CI](#testing--ci)
8. [Deployment](#deployment)
9. [Limitations & possible improvements](#limitations--possible-improvements)

---

## Features

- Upload documents (plain text, Markdown, PDF) and query them in natural language
- Answers are grounded in your documents only — the model cannot draw on outside knowledge
- Every answer includes source citations with the original document excerpts
- Real-time streaming responses via WebSocket (ActionCable)
- REST API with JWT authentication and a full OpenAPI reference at `/api-docs`
- Automatic document summarization on upload
- Automatic conversation titles generated from the first message
- Rate limiting on all API endpoints (60 req/min per IP, 100 req/min per token)

---

## Tech stack

**Backend**
- Ruby 3.4.9 / Rails 8.1.3
- PostgreSQL 18 with pgvector extension
- Solid Queue (jobs), Solid Cable (WebSocket)
- Rack::Attack (rate limiting)
- pdf-reader (PDF text extraction)

**Data & AI**
- OpenAI `text-embedding-3-small` (1536-dim embeddings)
- Claude Haiku 4.5 — question answering and conversation titles
- Claude Sonnet 4.6 — document summarization
- [RubyLLM](https://github.com/crmne/ruby_llm) for LLM client abstraction

**Frontend**
- Hotwire (Turbo + Stimulus), Tailwind CSS — server-rendered HTML

**Infrastructure**
- AWS S3 (file storage in production), local disk in development
- Fly.io (Paris, CDG region)
- GitHub Actions (CI/CD)

---

## Architecture

### Ingestion

```mermaid
flowchart LR
    A[Upload file] --> B[Active Storage\nS3 / local disk]
    B --> C[ChunkDocumentJob]
    C --> D[Extract text\nPDF or plain text]
    D --> E[TextChunker\n3000 chars · 300 overlap]
    E --> F[OpenAI embed\ntext-embedding-3-small]
    F --> G[pgvector\ndocument_chunks]
    B --> H[SummarizeDocumentJob]
    H --> I[Claude Sonnet 4.6\n≤ 80-word summary]
    I --> J[documents\nsummary saved]
```

### Query

```mermaid
flowchart LR
    A[User question] --> B[OpenAI embed\nquery vector]
    A -.->|first message only| T[GenerateConversationTitleJob]
    T --> U[Claude Haiku 4.5\ntitle generation]
    U --> V[conversations\ntitle saved]
    B --> C[pgvector cosine search\nuser-scoped · top 5]
    H[Conversation history\nup to 10 messages] --> D
    C --> D[Claude Haiku 4.5\nstrict RAG prompt]
    D --> E[Stream fragments\nActionCable]
    E --> F[Parse citations\n1 2 → MessageCitation]
    F --> G[Answer + sources]
```

### How RAG works in AskDoc

| Stage | Detail | Code |
|---|---|---|
| **Chunk** | Documents are split at paragraph boundaries, capped at 3000 characters, with 300-character overlap between consecutive chunks to preserve context across boundaries. | [text_chunker.rb](app/services/text_chunker.rb) |
| **Embed** | Each chunk at ingest time and each query at request time are embedded with OpenAI `text-embedding-3-small`. | [chunk_document_job.rb](app/jobs/chunk_document_job.rb) |
| **Retrieve** | The 5 nearest chunks by cosine similarity are fetched from pgvector, restricted to the current user's documents. | [chunk_retriever.rb](app/services/chunk_retriever.rb) |
| **Prompt** | Chunks are numbered and prepended as context. The system prompt forbids the model from using any knowledge outside the provided excerpts. | [question_answerer.rb](app/services/question_answerer.rb) |
| **Cite** | The model cites sources as `[1]`, `[2]`, etc. These are parsed, deduplicated, renumbered, and stored as `MessageCitation` records linked to the original `DocumentChunk`. | [citation_builder.rb](app/services/citation_builder.rb) |
| **Fallback** | Retrieval always returns the top-5 chunks by similarity, even if none are truly relevant — there's no similarity threshold. The system prompt instructs the model to judge whether the retrieved excerpts actually contain enough information, and if not, to respond with exactly: *"I could not find an answer in your documents."* | [question_answerer.rb](app/services/question_answerer.rb) |

---

## Design decisions

**pgvector instead of a dedicated vector database**

Chunk embeddings are stored in a `vector(1536)` column on `document_chunks` and queried by cosine distance through the `neighbor` gem. Keeping vectors next to the relational data makes per-user isolation a plain SQL `WHERE`, avoids syncing a second store, and keeps one backup.

*Trade-off:* searches are exact scans (no HNSW/IVFFlat index yet), and a dedicated engine such as Pinecone or Qdrant would scale further and offer hybrid search.

**Strict RAG: the model decides when there is no answer**

Retrieval always returns the top 5 chunks; there is no similarity threshold, because a fixed cutoff depends on the corpus and chunk size and is hard to calibrate. The system prompt forbids outside knowledge, sets temperature to 0.1, requires numbered citations, and tells the model to reply with exactly "I could not find an answer in your documents." if the excerpts are not enough.

*Trade-off:* correctness depends on the model following the prompt, tokens are spent on irrelevant chunks, and questions that need reasoning beyond the text get the fallback.

**Asynchronous answers (202 Accepted)**

`POST /api/v1/conversations/:id/messages` returns immediately with a pending assistant message; `AnswerConversationJob` generates the answer in the background. The web UI receives it over ActionCable (Turbo Streams); API clients poll `GET messages` until status is `complete` or `failed`. `CleanupStaleMessagesJob` marks any message still `pending` or `streaming` after 10 minutes as `failed`. This reuses one pipeline for both and keeps LLM calls off Puma threads.

*Trade-off:* the web UI shows tokens as they arrive, but API clients must poll and only see the completed answer.

**Model split: OpenAI for embeddings, Claude for generation**

Embeddings use OpenAI `text-embedding-3-small`, pinned in `config/initializers/ruby_llm.rb` (Anthropic has no first-party embedding model); Q&A uses Claude Haiku 4.5 for latency and cost, and one-off document summaries use Claude Sonnet 4.6 for quality. All go through `ruby_llm`.

*Trade-off:* two vendors and three model profiles to manage, and changing the embedding model means re-embedding every chunk.

**PostgreSQL-only infrastructure (Solid Queue, Cache, Cable)**

Jobs, cache and WebSocket pub/sub all run on the application's PostgreSQL database, so there is no Redis to operate or pay for.

*Trade-off:* lower throughput than Redis under heavy load, and Solid Cable delivers by polling the database.

**Stateless JWT (HS256)**

API tokens are HS256 JWTs signed with the Rails `secret_key_base` and valid for 24 hours; the algorithm is pinned on decode. Validating a token needs only the signature check plus loading the user.

*Trade-off:* tokens cannot be revoked before they expire, there is no refresh flow, and the signing key is shared with Rails sessions, so rotating it invalidates both. A dedicated key plus a per-user token version would address all three.

**OpenAPI spec generated from integration tests (rswag)**

`swagger/v1/swagger.yaml` is built from the specs in `spec/integration/` plus the shared definitions in `swagger_helper.rb`. Each spec runs the real request and checks it against the declared schema, and CI regenerates the file and fails if the committed one differs.

*Trade-off:* rswag specs need more boilerplate than plain request specs.

---

## Getting started

### Prerequisites

- Docker and Docker Compose
- An Anthropic API key and an OpenAI API key (required for document upload and AI features; the app boots and tests pass without them)

### Clone and configure

```bash
git clone https://github.com/alenesteibar/askdoc.git
cd askdoc
cp .env.example .env
# Edit .env — fill in ANTHROPIC_API_KEY and OPENAI_API_KEY for AI features.
# RAILS_MASTER_KEY is not used in development or test; leave it empty.
```

### Start the application

Start the database first to avoid a race condition on the first boot:

```bash
docker compose up -d db
docker compose run --rm web bin/rails db:prepare
docker compose up -d
```

The app is available at http://localhost:3000. On subsequent runs, `docker compose up -d` is self-contained — the entrypoint runs `db:prepare` automatically on server start.

### Create a first user

Sign up at http://localhost:3000/users/new, or load the seed account:

```bash
docker compose run --rm web bin/rails db:seed
# Creates test@test.com / password1234
```

See [Obtain a token](#obtain-a-token) to get a JWT for the API.

### Run the tests

Tests pass without real API keys — no external calls are made:

```bash
docker compose run --rm web bin/rspec
```

---

## API

All API endpoints require a JWT bearer token (HS256, 24-hour expiry). The full endpoint reference is at `/api-docs` — [live](https://askdoc.alenesteibar.com/api-docs) or [local](http://localhost:3000/api-docs).

### Obtain a token

```bash
curl -X POST https://askdoc.alenesteibar.com/api/v1/auth/token \
  -H "Content-Type: application/json" \
  -d '{"email": "you@example.com", "password": "your-password"}'
```

```json
{ "token": "eyJhbGciOiJIUzI1NiJ9..." }
```

### Ask a question

Asking a question is a two-step process: create a conversation, then send a message.

```bash
# 1. Create a conversation
curl -X POST https://askdoc.alenesteibar.com/api/v1/conversations \
  -H "Authorization: Bearer <token>"

# 2. Send a message (replace 1 with the returned conversation id)
curl -X POST https://askdoc.alenesteibar.com/api/v1/conversations/1/messages \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{"message": {"content": "What is the refund policy?"}}'
```

The API returns `202 Accepted` immediately with a pending assistant message:

```json
{
  "user_message": {
    "id": 1,
    "role": "user",
    "content": "What is the refund policy?",
    "status": null,
    "citations": [],
    "created_at": "2026-09-25T10:00:00.000Z"
  },
  "assistant_message": {
    "id": 2,
    "role": "assistant",
    "content": "",
    "status": "pending",
    "citations": [],
    "created_at": "2026-09-25T10:00:00.000Z"
  }
}
```

Poll `GET /api/v1/conversations/1/messages` until `status` is `"complete"` or `"failed"`:

```json
{
  "id": 2,
  "role": "assistant",
  "content": "Refunds are processed within 5 business days. [1]",
  "status": "complete",
  "citations": [
    {
      "id": 1,
      "document_id": 1,
      "document_title": "Q3 Refund Policy",
      "content": "Refunds are processed within 5 business days."
    }
  ],
  "created_at": "2026-09-25T10:00:00.000Z"
}
```

For the full endpoint reference — request/response schemas, error codes, rate limit headers — see the [API docs](https://askdoc.alenesteibar.com/api-docs).

---

## Testing & CI

```bash
docker compose run --rm web bin/rspec                    # full suite (36 spec files)
docker compose run --rm web bin/rspec spec/models/       # models only
docker compose run --rm web bin/rubocop -f github        # lint
docker compose run --rm web bin/brakeman --no-pager      # security scan
docker compose run --rm web bin/bundler-audit            # gem CVE audit
```

**CI** runs on every pull request and push to `main`:

| Job | What it checks |
|---|---|
| `scan_ruby` | Brakeman (static security analysis), bundler-audit (gem CVEs) |
| `scan_js` | importmap audit (JS dependency vulnerabilities) |
| `lint` | RuboCop with the Omakase style guide |
| `test` | Full RSpec suite + OpenAPI spec drift check |

The `test` job regenerates `swagger/v1/swagger.yaml` from the rswag integration specs and fails the build if the committed file differs from the output.

---

## Deployment

Deployed to [Fly.io](https://fly.io) in the Paris (CDG) region. Two VMs run in parallel:

| Process | Command |
|---|---|
| `app` | `./bin/thrust ./bin/rails server` |
| `solidq` | `bundle exec rake solid_queue:start` |

Each deploy runs `./bin/rails db:prepare` as a release command to apply pending migrations. File uploads are stored in AWS S3. Deployments trigger automatically on push to `main` via `.github/workflows/deploy.yml`.

---

## Limitations & possible improvements

- **Retrieval is fixed at top-5** — No re-ranking, MMR, or hybrid search. Relevant sections from different parts of a long document can be crowded out by more similar but less useful chunks.
- **No token budget management** — Chunks are concatenated without checking context window limits. A very large top-k or long individual chunks could silently truncate the prompt.
- **Embeddings are not updated on document edit** — Changing a document's title or description does not re-embed its chunks. Re-processing requires deleting and re-uploading the document.
- **No streaming in the REST API** — The WebSocket channel delivers streaming responses to the web UI, but REST API consumers must poll `GET messages`. A Server-Sent Events endpoint would give the same real-time experience without a WebSocket connection.
- **Documents are private to the uploading user** — There is no shared library or team workspace concept.
- **`CleanupStaleMessagesJob` is not on a recurring schedule** — The job exists (`app/jobs/cleanup_stale_messages_job.rb`) but must be enqueued manually; no recurring trigger is wired up in `config/queue.yml`.
- **Auth:** dedicated JWT signing key, token revocation (per-user token version + logout endpoint), refresh tokens.
