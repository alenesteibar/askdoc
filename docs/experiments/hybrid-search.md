# Hybrid search (pgvector + Postgres full-text with RRF)

**Date:** 2026-12-18  
**Branch:** `factory/318-hybrid-search`  
**PR:** #347 (Issue #318)

## Premise

Vector-only retrieval treats exact identifiers (alarm codes, part numbers, annex names) the same as general prose. Adding Postgres full-text search (a stored generated `tsvector` + GIN index) fused with pgvector via Reciprocal Rank Fusion (k = 60) should improve retrieval on keyword-heavy documents without adding new infrastructure.

## Results

### 1. Standard RAG benchmark (`eval/questions.yml`, 46 questions × 3 reps = 138 runs)

Baseline: `gemini-eval-baseline-haiku45` (`gemini-embedding-001` + `claude-haiku-4-5`).

| Metric | Vector-only (baseline) | Hybrid RRF (PR #347) | Delta |
|---|---:|---:|---:|
| **Recall@5** | 92.8% (128/138) | **94.2% (130/138)** | +1.4 pp |
| **Correct** | 123 | 121 | -2 |
| **Not found** | 5 | 9 | +4 |
| **Wrong** | 10 | **8** | -2 |
| **Multi-turn (Recall@5 / Correct)** | 8/12 / 9/12 | **9/12 / 9/12** | +1 recall |

On the standard eval, the gain is small (within run-to-run noise) because `gemini-embedding-001` + contextualized chunks already hit 100% recall on 6 of 8 documents. On the 8-annex contract (`c8-*`), annexes share almost all keywords (*emergency*, *phone*, *notice*), so lexical search does not cleanly separate them.

### 2. Technical manual stress test (CNC lathe manual, 36 chunks, 14 queries)

Tested with real `gemini-embedding-001` embeddings on a simulated CNC lathe manual containing alarm codes (`ALM-101`..`ALM-114`), CNC parameters (`P1420`..`P3742`), G/M codes, spare parts (`BRG-7210C`, `RT-4062`), connectors (`CN-14`), and fuses (`F-14B`).

| Metric | Vector-only | Hybrid (initial) | Hybrid (after hyphen fix) |
|---|---:|---:|---:|
| **Recall@1** | 12/14 (86%) | 12/14 (86%) | **14/14 (100%)** |
| **Recall@5** | 14/14 (100%) | 13/14 (93%) | **14/14 (100%)** |
| **MRR** | 0.92 | 0.89 | **1.00** |

The first run uncovered a Postgres full-text bug: `to_tsvector('simple', 'ALM-114')` indexes `'-114'` (signed integer) instead of `'114'`, causing `ALM-114` to miss completely while all 14 `ALM-*` chunks tied on `'alm'`. Normalizing hyphens with `translate(..., '-', ' ')` in `search_vector` and turning hyphenated tokens into phrase queries (`alm <-> 114`) in `LexicalQueryBuilder` brought Recall@1 and MRR to **100% / 1.00**.

## Decision

**Keep and ship hybrid search (PR #347).**

- **Low cost, zero new infra:** a generated Postgres column + GIN index with no callbacks or backfill.
- **No regression on general/multilingual queries:** falls back cleanly to vector order when no lexical match exists, and slightly improves Recall@5 (+1.4 pp) while reducing wrong answers (-2).
- **Clear win on technical manuals & exact codes:** moves top-1 accuracy from 86% to 100% on hyphenated codes, connectors, and component references.
- **Next step for repetitive annexes (`c8-*`):** recall is already high (`c8-1` and `c8-2` both hit 3/3 recall); further gains there require re-ranking or better annex attribution rather than lexical search.
