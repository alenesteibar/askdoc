# Experiment: chunk size and per-chunk context

How we decided on the chunker (PR #166) and the per-chunk context notes (PR #168), and why
batched context generation (PR #170) was discarded. Everything was measured with the
evaluation harness in `eval/` (`bin/rake eval:run`, `bin/rake eval:compare`).

## Setup

8 PDF documents, 42 questions, 3 repetitions per question (126 answers per variant), top-k 5,
a fresh user per repetition. Each answer is graded `correct`, `not_found` or `wrong` (a
look-alike value from another section appears). The repetitions give almost the same grade, so
the effective sample is about 42 questions. Most documents have sections with a near-identical
structure (contracts with annexes, a manual with three models, policies per grade or country,
three mills, three roles); the two contracts are the hardest. Rental conditions is a single long
paragraph.

## Variants

"New" refers to the new `TextChunker` from PR #166.

- **Old chunker**: the chunker in `main` before #166 (3000 characters).
- **New 1000** / **New 3000**: the new `TextChunker` with 1000 or 3000 characters, no context.
- **New 1000 + context** / **New 3000 + context**: the new `TextChunker` plus an LLM-written
  context note per chunk (one LLM call per chunk), used in the embedding and prepended to the
  chunk in the answer prompt.
- **New 1000 + batched context**: same as New 1000 + context, but one LLM call writes the notes
  for 10 consecutive chunks (see "Batched contexts").

## Overall results

| Variant | Correct | Not found | Wrong | Recall@5 |
|---|---|---|---|---|
| Old chunker | 93/126 (73.8%) | 21 | 12 | 83.3% |
| New 1000 | 66/126 (52.4%) | 8 | 52 | 83.3% |
| New 3000 | 87/126 (69.0%) | 9 | 30 | 83.3% |
| **New 1000 + context** | **112/126 (88.9%)** | 5 | **9** | **93.7%** |
| New 3000 + context | 91/126 (72.2%) | 14 | 21 | 84.9% |
| New 1000 + batched context | 99/126 (78.6%) | 9 | 18 | 88.1% |

## Correct rate per document

| Document | Old chunker | New 1000 | New 3000 | New 1000 + context | New 3000 + context | New 1000 + batched context |
|---|---|---|---|---|---|---|
| Contract, 3 annexes | 17% | 33% | 17% | 78% | 11% | 67% |
| Contract, 8 annexes | 29% | 14% | 29% | 81% | 43% | 57% |
| Aurora manual | 100% | 33% | 100% | 94% | 100% | 100% |
| Remote work policy | 100% | 67% | 100% | 94% | 83% | 89% |
| Travel policy | 100% | 60% | 100% | 100% | 100% | 87% |
| Cooperative history | 75% | 75% | 50% | 100% | 92% | 75% |
| Onboarding lists | 100% | 100% | 100% | 92% | 100% | 100% |
| Rental conditions | 100% | 75% | 75% | 75% | 75% | 58% |

## What the numbers show

- The new chunker alone does not help: New 1000 is clearly worse than the old chunker (52% vs
  74%, 52 wrong answers vs 12) and New 3000 is also worse (69% vs 74%, 30 wrong answers vs 12).
- New 1000 + context is the best variant: +15 points, fewer wrong answers and the best recall.
- The gain comes from the two contracts (look-alike sections): 17% -> 78% and 29% -> 81%. On the
  other six documents New 1000 + context and the old chunker are practically equal (84 vs 81
  correct answers out of 87, a net difference of 3 answers).
- Context helps only a little with 3000-character chunks (New 3000 + context is 72%), and does
  not beat the old chunker. So the new chunker and the context belong together; the chunker
  should not be merged without the context.
- Hypothesis (not verified): without context, small chunks do not say which model, annex or
  country a value belongs to, so the model picks a look-alike value.

## Cost

Measured in a separate run: 1 repetition, 8 documents, 42 questions, with tokens taken from the
app's LLM logs (only app calls; the harness grader is excluded).

| Variant | Answer prompt, tokens per question | Context generation (Haiku in / out) | Context re-embed |
|---|---|---|---|
| Old chunker | 2,928 | - | - |
| New 1000 | 1,202 | - | - |
| New 3000 | 2,676 | - | - |
| New 1000 + context | 1,366 | 56,816 / 2,699 (75 calls) | 15,436 |
| New 3000 + context | 2,933 | 28,864 / 1,252 (27 calls) | 14,290 |

Summaries (8 Sonnet calls, ~9.5k in / ~1.1k out) and ingestion embeddings (~13-14k tokens) are
the same in every variant.

- Smaller chunks make each answer prompt about half as long (2,928 -> 1,366 tokens per
  question), so New 1000 + context pays for its context generation with cheaper answers: about
  the same total cost as the old chunker in this run (roughly 0.135 $ vs 0.130 $ at Haiku 4.5
  prices of 1 $ / 5 $ per million tokens in / out).
- New 3000 + context is the most expensive variant and does not improve quality.
- Waiting time: New 1000 + context took 35 s per document on average and 60 s for the largest
  contract. This includes waiting for the document summary, so it is not only context time.

## Batched contexts (tested, discarded)

Idea: reduce the wait by writing the notes for 10 consecutive chunks in one LLM call (JSON, one
note per chunk, the last note passed to the next batch) and embedding each batch in one call. If
the model returns the wrong number of notes, the call is retried once and then falls back to one
chunk per call. 3 repetitions, same harness.

| | New 1000 + context | New 1000 + batched context |
|---|---|---|
| Correct | 112/126 (88.9%) | 99/126 (78.6%) |
| Not found / wrong | 5 / 9 | 9 / 18 |
| Recall@5 | 93.7% | 88.1% |
| Mean context wait | 35.4 s | 21.2 s (max 30.5 s) |

It fails both checks we set (correct rate within 3 points of 88.9%, wait at least 2x shorter).
The drop is in the contracts (3 annexes: 67%, 8 annexes: 57%), where the context matters most:
writing 10 notes in one call gives worse notes than one call per chunk. In one batch the model
returned the wrong number of notes, which needed the retry and the single-chunk fallback. Token
usage for this variant was not measured reliably, and it is not needed for the decision.

## Decision

- Use the new `TextChunker` (1000 characters) together with one context note per chunk.
- Keep one LLM call per chunk; batching is discarded.
- The document is searchable only after its contexts exist.

## Limits

Synthetic documents, small sample, and contracts designed to be hard, so +15 points is an upper
bound for real documents. The cost figures come from one repetition and approximate prices. In
`rental_conditions`, 3 of its 12 answers are wrong in every variant that uses the new chunker;
this is still to be inspected, together with the 14 failed answers of New 1000 + context.
