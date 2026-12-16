# Embedding model comparison

**Date:** 2026-12-16  
**Branch:** `experiment/301-embedding-benchmark`  
**Issue:** #301

## Goal

Find out whether switching from OpenAI's `text-embedding-3-small` to `text-embedding-3-large` or Google's `gemini-embedding-001` improves search quality — especially when users ask questions in Spanish or Basque over English PDFs — without changing the `vector(1536)` column or hurting speed.

## Short answer

**We switched to `gemini-embedding-001` (at 1,536 dimensions).**

- In **Spanish and Basque**, Gemini clearly beats both OpenAI models (**87.5% correct** in both languages vs. 71.9% for `3-small` and 62.5% for `3-large` in Basque).
- In **English**, Gemini matches or slightly beats `3-small` (89.3% vs. 88.1% Recall@5) and gets 100% on 6 of 8 PDFs. `3-large` wins in English overall (94.0% Recall@5), solely on the two repetitive multi-annex contracts — a gap better solved by hybrid keyword + vector search (#318) than by giving up multilingual quality.
- **Speed** is practically the same for users (+89 ms median per question, with fewer slow spikes than `3-small`).
- **Cost** is negligible in practice (~$0.55/month for 1,000 docs + 10,000 queries, under 2% of total LLM spend, and covered by the $10/month included Gemini credits).

---

## Setup

All three models were tested at **1,536 dimensions** (`LlmModels::EMBEDDING_DIMENSIONS = 1536`) with the rest of the pipeline unchanged (`claude-haiku-4-5` for answers and chunk context, `gpt-4.1-mini` for summaries).

- **English (same-language):** `eval/questions.yml` — 42 questions across 8 English PDFs, 2 repetitions (84 runs per model).
- **Spanish + Basque (cross-lingual):** 16 questions covering all 8 English PDFs, asked in both Spanish and Basque — 32 questions, 2 repetitions (64 runs per model: 32 ES + 32 EU).
- **Query speed:** 30 single-query calls per model (15 EN + 15 ES/EU) after 1 warm-up call.
- **Ingestion speed & tokens:** measured from `[RubyLLM] embed` logs during document processing.

---

## Results

### Search and answer quality

| Metric | `text-embedding-3-small` | `text-embedding-3-large` (1536) | `gemini-embedding-001` (1536) |
|---|---:|---:|---:|
| **English — Recall@5 / Correct** (84 runs) | 88.1% / 81.0% | **94.0% / 90.5%** | 89.3% / 82.1% |
| **Spanish — Recall@5 / Correct** (32 runs) | 84.4% / 81.3% | 84.4% / 81.3% | **87.5% / 87.5%** |
| **Basque — Recall@5 / Correct** (32 runs) | 75.0% / 71.9% | 71.9% / 62.5% | **87.5% / 87.5%** |
| **ES + EU combined — Correct** (64 runs) | 76.6% (49/64) | 71.9% (46/64) | **87.5% (56/64)** |

Where English differed: on 6 of 8 PDFs (`travel`, `manual`, `remote`, `hch`, `ob`, `rent`), Gemini scored **100% / 100%**. All of `3-large`'s English lead came from the two multi-annex contracts (`services_contract_3_annexes.pdf` and `services_contract_8_annexes.pdf`), where annexes share near-identical wording and differ mainly by one keyword (`cleaning`, `swimming pool`, `parking`, `Pyrosafe`).

### Speed

| Metric | `text-embedding-3-small` | `text-embedding-3-large` (1536) | `gemini-embedding-001` (1536) |
|---|---:|---:|---:|
| **Query median / P95** (30 calls) | 265 ms / 621 ms | **256 ms / 331 ms** | 354 ms / 455 ms |
| **Query max** (30 calls) | 1,086 ms | **457 ms** | 521 ms |
| **Ingestion batch median / P95** | 388 ms / 903 ms | **343 ms / 835 ms** | 502 ms / 958 ms |

Gemini adds ~0.09 seconds to a typical ~1.5-second answer (unnoticeable to users) and had tighter tail latency than `text-embedding-3-small` (no >1 s spikes).

### Cost

Average measured volume: **~3,520 tokens per document** (initial chunks + contextualized chunks) and **~16 tokens per question**.

| Usage | `text-embedding-3-small` ($0.02/1M) | `text-embedding-3-large` ($0.13/1M) | `gemini-embedding-001` ($0.15/1M) |
|---|---:|---:|---:|
| **Per document ingested** | $0.00007 | $0.00046 | $0.00053 |
| **Per 1,000 questions** | $0.00032 | $0.00208 | $0.00240 |
| **1,000 docs + 10,000 questions / month** | $0.07 | $0.48 | $0.55 *(covered by $10/mo Gemini credits)* |

For comparison, the chat LLM calls for that same monthly volume cost ~$25–$40, so embeddings stay under 2% of total spend regardless of model.

---

## Technical notes

- `RubyLLM.embed(..., dimensions: 1536)` works for both `text-embedding-3-large` and `gemini-embedding-001` (single and batch).
- Truncated 1,536-dim `gemini-embedding-001` vectors are not unit-normalized (`l2_norm ≈ 0.696`), which is fine because `ChunkRetriever` and `DocumentSearcher` use `pgvector` cosine distance (`distance: :cosine`), which normalizes internally.
- Chunks (`TextChunker::SIZE = 1000` chars + 1 short context sentence ≈ 350 tokens max) stay well under `gemini-embedding-001`'s 2,048-token input limit.
- Gemini's embed API does not return `input_tokens` in `embedding.ruby_llm` notifications (unlike OpenAI).
- **Production rollout:** old OpenAI vectors cannot be mixed with Gemini vectors; set `GEMINI_API_KEY` in Fly.io secrets and clear or re-embed existing documents.
- **Next step:** add hybrid search (`pgvector` + Postgres `tsvector` with RRF) in **#318** to recover the remaining keyword-heavy misses on multi-annex contracts without losing Gemini's multilingual strength.
