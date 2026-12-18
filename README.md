# AskDoc

A web application and REST API for asking questions about your own documents. Upload a file, ask a question, and get an answer generated from passages retrieved from your documents — the source excerpts are cited alongside each answer.

**[Live app](https://askdoc.alenesteibar.com)** · **[API docs](https://askdoc.alenesteibar.com/api-docs)** · [![CI](https://github.com/alenesteibar/askdoc/actions/workflows/ci.yml/badge.svg)](https://github.com/alenesteibar/askdoc/actions/workflows/ci.yml)

[Architecture](#architecture) · [Design decisions](#design-decisions) · [API docs](https://askdoc.alenesteibar.com/api-docs) · [Getting started](#getting-started)

---

## Features

* Upload PDF documents (up to 100 pages) and ask questions about them in natural language
* Answers are drawn only from your documents, with numbered citations to the source excerpts; the model is instructed to say so when the excerpts are not enough
* Streaming answers in the web UI (WebSocket); REST API with JWT authentication, OpenAPI docs at `/api-docs`, and polling for the completed answer
* Semantic document search in the web UI (user-scoped)
* Automatic structured document summaries (overview, key points, document type, entities) and conversation titles in the user's language
* Rate limiting on the API, login and sign-up, plus a per-user daily question limit

---

## Tech stack

**Backend**
- Ruby 3.4.13 / Rails 8.1.4.1
- PostgreSQL 18 with pgvector extension
- Solid Queue (jobs), Solid Cable (WebSocket)
- Rack::Attack (rate limiting)
- pdf-reader (PDF text extraction)

**Data & AI**
- Google Gemini `gemini-embedding-001` (1536-dim embeddings)
- Claude Haiku 4.5 — question answering, follow-up query rewriting and per-chunk context notes
- OpenAI `gpt-4.1-mini` — structured document summarization
- OpenAI `gpt-5.4-nano` — conversation titles
- [RubyLLM](https://github.com/crmne/ruby_llm) for LLM client abstraction (models centralized in [`LlmModels`](app/models/llm_models.rb))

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
    B --> C[ProcessDocumentJob\nresumable steps]
    C --> D[Extract text\nPDF ≤ 100 pages]
    D --> E[TextChunker\n1000 chars · paragraph-based]
    E --> F[Gemini embed\ngemini-embedding-001]
    F --> G[pgvector\ndocument_chunks]
    G --> I[OpenAI gpt-4.1-mini\nstructured summary]
    I --> J[documents\nsummary & metadata saved]
    J --> L[Claude Haiku 4.5\nparallel 8-chunk windows\n≤ 20-word context note]
    L --> M[re-embed & persist per window\nupdate document_chunks]
    M --> P[document processed\nsearchable]
```

### Query

```mermaid
flowchart LR
    A[User question] --> B[Gemini embed\nquery vector]
    A -.->|first message only| T[GenerateConversationTitleJob]
    T --> U[OpenAI gpt-5.4-nano\ntitle generation]
    U --> V[conversations\ntitle saved]
    B --> C[Hybrid search\npgvector + full-text · RRF\nuser-scoped · top 5]
    H[Conversation history\nup to 10 messages] --> D
    H -.->|follow-ups only| R[Claude Haiku 4.5\nstandalone query rewrite] --> B
    C --> D[Claude Haiku 4.5\nstrict RAG prompt]
    D --> E[Stream fragments\nActionCable]
    E --> F[Parse citations\n1 2 → MessageCitation]
    F --> G[Answer + sources]
```

### How RAG works in AskDoc

| Stage | Detail | Code |
|---|---|---|
| **Chunk** | Split at blank lines into paragraphs.<br>Long paragraphs are cut into sentences; short ones are merged up to 1000 characters (`CHUNK_SIZE`). | [text_chunker.rb](app/services/text_chunker.rb) |
| **Contextualise** | After chunking and summarizing, chunks are processed in parallel windows of 8 (up to 4 threads, with 2 preceding chunks of overlap). Each chunk gets a single concise sentence (Claude Haiku 4.5, max 20 words) situating it within the document using the structured document context (type, entities, summary, key points) and surrounding text. The note is prepended before re-embedding so the vector captures the chunk's role, not just its text. | [chunk_context_generator.rb](app/services/chunk_context_generator.rb) · [document_contextualizer.rb](app/services/document_contextualizer.rb) · [process_document_job.rb](app/jobs/process_document_job.rb) |
| **Embed** | Each chunk is first embedded as plain text during the chunking step. As each contextualization window completes, its chunks are re-embedded and saved together as `"context note\n\nchunk text"`, replacing the plain vectors (if a window fails, the plain vectors stay). Queries are embedded as-is at request time. Both use Google Gemini `gemini-embedding-001` truncated to 1536 dimensions. | [process_document_job.rb](app/jobs/process_document_job.rb) · [document_contextualizer.rb](app/services/document_contextualizer.rb) · [chunk_retriever.rb](app/services/chunk_retriever.rb) |
| **Retrieve** | The top 20 chunks by cosine similarity (pgvector) and the top 20 by Postgres full-text rank (`OR` query over a weighted `tsvector`) are merged with Reciprocal Rank Fusion (k = 60), and the best 5 are kept, restricted to the current user's documents. Exact keywords such as annex names or error codes boost the matching chunk; when nothing matches lexically, the vector order is used. Follow-up questions are first rewritten into a standalone query (using the recent user and assistant turns) before embedding; the first question is used as is. | [chunk_retriever.rb](app/services/chunk_retriever.rb) · [follow_up_query_rewriter.rb](app/services/follow_up_query_rewriter.rb) · [conversation_context_builder.rb](app/services/conversation_context_builder.rb) |
| **Prompt** | Chunks are numbered and sent to the model. When a chunk has a context note, it is prepended before the chunk text. The system prompt forbids the model from using any knowledge outside the provided excerpts. | [question_answerer.rb](app/services/question_answerer.rb) |
| **Cite** | The model cites sources as `[1]`, `[2]`, etc. These are parsed, deduplicated, renumbered, and stored as `MessageCitation` records linked to the original `DocumentChunk`. | [citation_builder.rb](app/services/citation_builder.rb) |
| **Fallback** | No similarity threshold is used; the model decides when the retrieved excerpts are not enough — see [Strict RAG](#design-decisions). | [question_answerer.rb](app/services/question_answerer.rb) |

---

## Design decisions

**<ins>pgvector instead of a dedicated vector database</ins>**

Chunk embeddings are stored in a `vector(1536)` column on `document_chunks` and queried by cosine distance through the `neighbor` gem. Keeping vectors next to the relational data makes per-user isolation a plain SQL `WHERE`, avoids syncing a second store, and keeps one backup.

*Trade-off:* searches are exact scans (no HNSW/IVFFlat index yet), and a dedicated engine such as Pinecone or Qdrant would scale further.

**<ins>Strict RAG: the model decides when there is no answer</ins>**

Retrieval always returns the top 5 chunks; there is no similarity threshold, because a fixed cutoff depends on the corpus and chunk size and is hard to calibrate. The system prompt forbids outside knowledge, sets temperature to 0.1, requires numbered citations, and instructs the model to answer in the user's language. When the excerpts are not enough, the model replies with one short sentence in that language and no citations; the eval grader treats an answer with no citations as not found. The English sentence "I could not find an answer in your documents." is only used when no chunks are retrieved at all.

*Trade-off:* correctness depends on the model following the prompt, tokens are spent on irrelevant chunks, and questions that need reasoning beyond the text get the fallback.

**<ins>Asynchronous answers (202 Accepted)</ins>**

`POST /api/v1/conversations/:id/messages` returns immediately with a pending assistant message; `AnswerConversationJob` generates the answer in the background. The web UI receives it over ActionCable (Turbo Streams); API clients poll `GET messages` until status is `complete` or `failed`. `CleanupStaleMessagesJob` marks any message still `pending` or `streaming` after 10 minutes as `failed` with `failure_reason: "timeout"`. This reuses one pipeline for both and keeps LLM calls off Puma threads.

*Trade-off:* the web UI receives tokens as they arrive; API clients get no push and must poll. While the status is `streaming`, `content` is still `""` in the database — the answer is written atomically on completion — so clients must wait for `complete`.

**<ins>Model split: Gemini for embeddings; OpenAI for summaries & titles; Claude for Q&A and chunk context</ins>**

All model names are centralized in [`app/models/llm_models.rb`](app/models/llm_models.rb). Embeddings use Google Gemini `gemini-embedding-001` at 1536 dimensions for strong multilingual and cross-lingual retrieval (see [`docs/experiments/embedding-model-comparison.md`](docs/experiments/embedding-model-comparison.md)); Q&A, follow-up query rewriting and per-chunk context generation use Claude Haiku 4.5 for latency and cost; structured document summaries use OpenAI `gpt-4.1-mini` over the Chat Completions protocol (because `ruby_llm`'s default Responses protocol sends a reasoning field that non-reasoning models reject); and conversation titles use OpenAI `gpt-5.4-nano`. All go through `ruby_llm`.

*Trade-off:* three vendors and four model profiles to manage, and changing the embedding model means re-embedding every chunk.

**<ins>PostgreSQL-only infrastructure (Solid Queue, Cable)</ins>**

Jobs and WebSocket pub/sub all run on the application's PostgreSQL database, so there is no Redis to operate or pay for.

*Trade-off:* lower throughput than Redis under heavy load, and Solid Cable delivers by polling the database.

**<ins>Stateless JWT (HS256)</ins>**

API tokens are HS256 JWTs signed with the Rails `secret_key_base` and valid for 24 hours; the algorithm is pinned on decode. Validating a token needs only the signature check plus loading the user.

*Trade-off:* tokens cannot be revoked before they expire, there is no refresh flow, and the signing key is shared with Rails sessions, so rotating it invalidates both. A dedicated key plus a per-user token version would address all three.

**<ins>OpenAPI spec generated from integration tests (rswag)</ins>**

`swagger/v1/swagger.yaml` is built from the specs in `spec/integration/` plus the shared definitions in `swagger_helper.rb`. Each spec runs the real request and checks it against the declared schema, and CI regenerates the file and fails if the committed one differs.

*Trade-off:* rswag specs need more boilerplate than plain request specs.

---

## Getting started

### Prerequisites

- Docker and Docker Compose
- API keys for Anthropic, OpenAI, and Google Gemini (required for document upload and AI features; the app boots and tests pass without them)

### Clone and configure

```bash
git clone https://github.com/alenesteibar/askdoc.git
cd askdoc
cp .env.example .env
# Edit .env — fill in ANTHROPIC_API_KEY, OPENAI_API_KEY, and GEMINI_API_KEY for AI features.
# RAILS_MASTER_KEY is not used in development or test; leave it empty.
```

### Start the application

```bash
docker compose up -d
```

The entrypoint runs `db:prepare` on start, so the database is created and migrated automatically. The app is available at http://localhost:3000. The `css` service rebuilds Tailwind whenever a stylesheet or view changes.

### Create a first user

Sign up at http://localhost:3000/users/new, or load the seed account (development only):

```bash
docker compose exec web bin/rails db:seed
# Creates test@test.com / password1234
```

See the [API](#api) section to get a JWT.

### Run the tests

Tests pass without real API keys — no external calls are made:

```bash
docker compose exec web env RAILS_ENV=test bin/rails db:test:prepare
docker compose exec web bin/rspec
```

---

## API

The OpenAPI reference at `/api-docs` — [live](https://askdoc.alenesteibar.com/api-docs) · [local](http://localhost:3000/api-docs) — is interactive: paste a token into the **Authorize** button to try any endpoint in the browser. All endpoints except `POST /api/v1/auth/token` require a JWT bearer token (24-hour expiry). No sign-up endpoint — create an account at `/users/new` first.

All errors use `{ "error": { "code": "...", "message": "..." } }`; validation errors add a `"details"` array.

| Step | Call | Notes |
|------|------|-------|
| Authenticate | `POST /api/v1/auth/token` | Returns a JWT |
| Upload document | `POST /api/v1/documents` | file required, application/pdf (max 100 pages); poll `GET /documents/:id` until `status: "processed"` |
| Create conversation | `POST /api/v1/conversations` | No request body |
| Send question | `POST /api/v1/conversations/:id/messages` | Returns `202 Accepted` immediately; see the Asynchronous answers entry in [Design decisions](#design-decisions) |
| Poll for answer | `GET /api/v1/conversations/:id/messages` | Returns a bare array; filter by message id; poll every 1–2 s |

The examples require [`jq`](https://jqlang.org); `TOKEN` and `CONVERSATION_ID` come from the Authenticate and Create conversation steps above.

```bash
BASE_URL=https://askdoc.alenesteibar.com  # or http://localhost:3000

MESSAGE_ID=$(curl -s -X POST "$BASE_URL/api/v1/conversations/$CONVERSATION_ID/messages" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"message": {"content": "What is the refund policy?"}}' | jq -r .assistant_message.id)

curl -s "$BASE_URL/api/v1/conversations/$CONVERSATION_ID/messages" \
  -H "Authorization: Bearer $TOKEN" | jq ".[] | select(.id == $MESSAGE_ID)"
```

Completed response:

```json
{
  "id": 2, "role": "assistant",
  "content": "Refunds are processed within 5 business days. [1]",
  "status": "complete", "failure_reason": null,
  "citations": [{ "id": 1, "document_id": 1, "document_title": "Q3 Refund Policy", "content": "Refunds are processed within 5 business days." }],
  "created_at": "..."
}
```

- `content` is `""` while `status` is `"pending"` or `"streaming"` — it is written atomically on `"complete"`.
- On `"failed"`, check `failure_reason`: `"timeout"` or `"llm_error"` → re-send the question; document `failure_reason` values `"no_text"` (scanned PDF) or `"processing_error"` → re-upload.
- No processed documents → `409` (`no_processed_documents`). Over 50 questions per rolling 24-hour window → `429` (`daily_question_limit`).

---

## Testing & CI

```bash
docker compose exec web bin/rspec                                                      # full suite
docker compose exec web bin/rspec spec/models/                                         # models only
docker compose exec web bin/rubocop                                                    # lint
docker compose exec web bin/brakeman --no-pager                                        # security scan
docker compose exec web bin/bundler-audit                                              # gem CVE audit
docker compose exec web env RAILS_ENV=test bin/rails rswag:specs:swaggerize            # regenerate OpenAPI spec
```

The suite covers models, services, jobs, requests, serializers, channels, and integration specs; LLM and embedding calls are stubbed so the suite runs without API keys.

**CI** runs on every pull request and push to `main`:

| Job | What it checks |
|---|---|
| `scan_ruby` | Brakeman (static security analysis), bundler-audit (gem CVEs) |
| `scan_js` | importmap audit (JS dependency vulnerabilities) |
| `lint` | RuboCop with the Omakase style guide |
| `test` | Full RSpec suite + OpenAPI spec drift check |
| `deploy` | Deploys to Fly.io; runs only on push to `main`, after all other jobs pass |

The `test` job regenerates `swagger/v1/swagger.yaml` from the rswag integration specs and fails the build if the committed file differs from the output. If the drift check fails, run the swaggerize command above and commit the result.

### RAG evaluation harness

An automated eval harness lives in `eval/` — it replaces manually uploading documents, asking questions in new conversations, and reading answers. It uploads a dataset of documents, asks each question in an isolated conversation, grades answers deterministically (correct / not_found / wrong), and computes retrieval recall@5 by calling `ChunkRetriever` directly inside the Rails process.

```bash
# Run inside the already-running web container (not run --rm):
docker compose exec web bin/rake eval:run

# Skip confirmation, set repetitions:
docker compose exec web bin/rake eval:run YES=1 REPS=3

# Compare two result files:
docker compose exec web bin/rake 'eval:compare[tmp/eval/run_a.json,tmp/eval/run_b.json]'
```

Results are written to `tmp/eval/` (git-ignored). See [`eval/README.md`](eval/README.md) for the dataset format and the branch-overlay workflow for comparing pipeline variants.

**Experiment reports:**
- [`docs/experiments/chunking-and-context.md`](docs/experiments/chunking-and-context.md) — chunk size and per-chunk context experiment.
- [`docs/experiments/llm-model-comparison.md`](docs/experiments/llm-model-comparison.md) — LLM model comparison across context generation, summarization, and question answering.

---

## Deployment

Deployed to [Fly.io](https://fly.io/) in the Paris (`cdg`) region. A push to `main` deploys only after the CI jobs pass (see [Testing & CI](#testing--ci)).

* **Process** — single `1gb` / 1 shared CPU machine running Thruster + Puma with Solid Queue in-process (`SOLID_QUEUE_IN_PUMA=true`)
* **Database** — PostgreSQL on Fly.io (Fly Postgres, deployed as its own app), with the pgvector extension
* **Release command** — `./bin/rails db:prepare` runs before traffic switches over on each deploy
* **File storage** — AWS S3 in production
* **Configuration** — required secrets and environment variables are listed in [`.env.example`](.env.example)

### Production topology

AskDoc runs on a single always-on 1 GB Fly.io machine (`auto_stop_machines = 'off'`, `min_machines_running = 1`) with Solid Queue running inside Puma (`SOLID_QUEUE_IN_PUMA=true`). This keeps idle cost low while staying responsive for visitors, and avoids the memory and CPU pressure that hit the previous 512 MB machines during RAG queries.

Alternatives considered and rejected:
* **Scale-to-zero / auto-stop** — adds cold starts and previously killed an in-flight request.
* **2 × 512 MB machines** — costs more without sharing memory between web and background work.
* **Async/inline job adapter** — loses job persistence and retries across restarts.

---

## Limitations & possible improvements

- **Retrieval is fixed at top-5** — Retrieval is hybrid (vector + full-text, fused with RRF), but there is no re-ranking or MMR. Relevant sections from different parts of a long document can be crowded out by more similar but less useful chunks.
- **No vector index** — Retrieval is an exact scan; add an HNSW index once the number of chunks makes search slow.
- **Retrieval is not scoped to a single document** — Questions are always answered across all of the user's documents; there is no way to target a specific one.
- **No streaming in the REST API** — REST consumers must poll `GET messages`; a Server-Sent Events endpoint would give real-time delivery without a WebSocket connection.
- **Scanned PDFs are not supported** — `pdf-reader` extracts the text layer only; image-only PDFs are marked `failed` with `failure_reason: no_text`.
- **Open sign-up** — Anyone can create an account; spend is bounded by the per-user daily question limit, the sign-up throttle (10 per IP per hour), and the IP/token rate limits, but the app's LLM keys remain a shared cost.
- **Minimal token auth** — JWTs are signed with `secret_key_base`, cannot be revoked and have no refresh flow; a dedicated signing key, a per-user token version with a logout endpoint, and refresh tokens would address this.
