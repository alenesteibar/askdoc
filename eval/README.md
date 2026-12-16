# AskDoc RAG Evaluation Harness

Automated evaluation of the RAG pipeline. Replaces the manual process of uploading documents,
asking questions in new conversations, and reading answers.

## Quick start

> **Important:** use `docker compose exec web` (not `run --rm web`). The harness calls
> `localhost:3000` to reach the Rails API; that address only resolves inside the already-running
> `web` container. `run --rm` creates a new, isolated container where port 3000 is not bound.

```bash
# 1. Make sure the stack is up:
docker compose up -d

# 2. Run the harness (inside the running web container):
docker compose exec web bin/rake eval:run

# Skip the confirmation prompt:
docker compose exec web bin/rake eval:run YES=1

# Change repetitions (default 3):
docker compose exec web bin/rake eval:run REPS=5

# Compare two result files:
docker compose exec web bin/rake 'eval:compare[tmp/eval/run_a.json,tmp/eval/run_b.json]'
```

Results are written to `tmp/eval/` (git-ignored; survives branch switches).

## Dataset format (`eval/questions.yml`)

```yaml
- id: q1                        # unique identifier shown in the report
  document: my_doc.pdf          # filename inside eval/documents/
  question: "What is the max file size?"
  expected:
    - "100 MB"                  # ALL strings must appear in the answer
  forbidden:
    - "200 MB"                  # ANY string present → "wrong" grade
```

`forbidden` may be an empty list.

A case may add an optional `history`: earlier turns of the conversation.

```yaml
  history:
    - role: user
      content: "What is the emergency number for the pool?"
    - role: assistant
      content: "It is 900 802 802."
```

The runner writes these turns straight into the DB (assistant turns as `complete`) and sends
only the final `question` through the API. Seeded messages are backdated 25 hours (a few
seconds apart, to keep their order), so they do not count towards `Message::DAILY_QUESTION_LIMIT`.
`Runner::MAX_QUESTIONS` is 48 and must stay below that limit (50).

## Documents (`eval/documents/`)

The dataset contains 8 PDF documents and 46 questions. The PDFs are generated from
plain text sources and contain no Markdown headings — text runs as continuous paragraphs,
as is typical of a PDF exported from a word processor or contract template.

| File | Content |
|------|---------|
| `aurora_purifier_manual.pdf` | Air purifier user manual: modes, filter replacement, error codes |
| `harvest_cooperative_history.pdf` | History of the Valle Verde olive oil cooperative and its three mills |
| `onboarding_checklists.pdf` | Onboarding checklists for engineers, designers, and sales representatives |
| `remote_work_policy.pdf` | Remote work rules, country-specific allowances, and stipend amounts |
| `rental_conditions_premises.pdf` | Commercial lease conditions: rent schedule, deposit, termination notice |
| `services_contract_3_annexes.pdf` | Cleaning services contract with 3 annexes (scope, pricing, SLAs) |
| `services_contract_8_annexes.pdf` | Cleaning services contract with 8 annexes (extended scope and terms) |
| `travel_expense_policy.pdf` | Employee travel expense policy: limits, submission deadlines, approvals |

Four of the questions are multi-turn cases (`mt-*`) with a seeded `history`: relative references
(`mt-annex-next`, `mt-rent-year-before`, `mt-travel-grade`) and a topic change (`mt-topic-change`,
earlier turns about the pool, final question about heating).

The harness supports `.pdf` files; the file's MIME type is inferred from the extension
and sent in the multipart upload so the app's content-type validation passes.
Supported by the app: `application/pdf`.

## Grading

| Grade       | Condition                                                         |
|-------------|-------------------------------------------------------------------|
| `timeout`   | Answer not complete after 180 s (the run continues)               |
| `correct`   | All `expected` strings present AND no `forbidden` string present  |
| `not_found` | Not correct, and the answer has no citations (any language)       |
| `wrong`     | Not correct, and the answer has citations                         |

Before matching, the answer and the `expected`/`forbidden` strings are normalized:
case-folded, `€`/`euro`/`euros` removed and whitespace collapsed. So "Eleven" matches
`eleven` and "€3,750" matches `3,750 euros`. Matching is still substring-based, so keep
`forbidden` to values that only appear in a wrong answer, not values a correct answer
may cite as supporting detail (e.g. the monthly rent when the question asks for the deposit).

## Recall@k

Computed by calling `ChunkRetriever` directly inside the Rails process (same stored embeddings,
deterministic). Score = 1 if **all** `expected` strings appear across the top-k retrieved chunks.
`k` = `ChunkRetriever::CHUNK_LIMIT` (currently 5).

The query is the one production retrieves with (`ConversationContextBuilder#retrieval_query`), read
right after the final question is sent, while the answer is still pending. For single-turn cases it
is the question itself; for multi-turn cases it is the standalone query rewritten from the history, so
the eval run calls the real rewriter (it needs LLM API keys). The eval does not know how that query is
built, so a new strategy is measured by comparing result files from before and after the change.

When the dataset has multi-turn cases, the report ends with
`Multi-turn: correct X/N, recall@k Y/N`.

## Result JSON fields

Each run entry in the JSON output includes:

| Field | Description |
|-------|-------------|
| `multi_turn` | `true` for cases with a `history` |
| `grade` | `correct`, `not_found`, `wrong`, or `timeout` |
| `recall_at_k` | `true` if all expected strings appear in the top-k retrieved chunks |
| `retrieved_chunk_ids` | IDs of the chunks returned by `ChunkRetriever` |
| `chunk_stats` | `count`, `min_length`, `median_length`, `max_length` from the DB for this repetition |

The top-level `summary.multi_turn` has `runs`, `correct` and `recall_hits` for the multi-turn runs.

## Comparing pipeline variants

Each variant lives on a separate branch. Overlay the harness onto any branch:

```bash
git checkout feature/new-chunker -- eval lib/tasks/eval.rake
docker compose exec web bin/rake eval:run YES=1 EVAL_LABEL=new-chunker
# results go to tmp/eval/new-chunker_<ts>.json

git checkout main -- eval lib/tasks/eval.rake
docker compose exec web bin/rake eval:run YES=1 EVAL_LABEL=main
# results go to tmp/eval/main_<ts>.json

docker compose exec web bin/rake 'eval:compare[tmp/eval/main_<ts>.json,tmp/eval/new-chunker_<ts>.json]'
```

## ENV options

| Variable     | Default                       | Description                          |
|--------------|-------------------------------|--------------------------------------|
| `REPS`       | `3`                           | Repetitions per question             |
| `YES`        | (unset)                       | Set to `1` to skip confirmation      |
| `BASE_URL`   | `http://localhost:3000`       | App base URL                         |
| `EVAL_LABEL` | `<branch>/<short sha>`        | Label written into the result file   |
