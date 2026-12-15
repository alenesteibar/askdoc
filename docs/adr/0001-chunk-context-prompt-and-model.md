# ADR 0001: Shorten chunk context prompt and keep `claude-haiku-4-5`

- **Status:** Accepted
- **Date:** 2026-12-15
- **Issue:** #273

## Context

Most of the latency in `ChunkContextGenerator` comes from output token generation. Previously, `INSTRUCTIONS` allowed one or two sentences (up to 40 words) per chunk using `claude-haiku-4-5`.

We wanted to test whether:
1. Tightening the prompt to a **single concise sentence (maximum 20 words)** reduces latency and token usage without hurting retrieval quality.
2. Switching `LlmModels::CONTEXT` to a cheaper/faster OpenAI model (`gpt-4.1-mini` or `gpt-5.4-nano`) matches or improves quality.

## Experiment

Two measurements were run:
- **Latency, tokens & cost:** a 22-page PDF (`askdoc-software-factory-report.pdf`, 69 chunks, 9 windows of 8 chunks, `MAX_CONCURRENCY = 4`) with pricing from `RubyLLM.models`.
- **Retrieval & answer quality:** the AskDoc RAG eval harness (`bin/rake eval:run`, 42 questions × 3 repetitions = 126 runs across 8 PDFs), compared against the `window-8` baseline (`claude-haiku-4-5`, ≤40 words).

| Variant | Model | Wall-clock (22p) | Out tokens (22p) | Cost (22p) | Correct (/126) | Wrong | NotFound | Recall@5 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Baseline (≤40w) | `claude-haiku-4-5` | 15.94s | 3,081 | $0.04144 | 105 (83.3%) | 11 | 10 | 92.9% |
| **Short (≤20w)** | **`claude-haiku-4-5`** | **11.16s (-30%)** | **2,119 (-31%)** | **$0.03663 (-12%)** | **105 (83.3%)** | **7** | 14 | **90.5%** |
| Short (≤20w) | `gpt-4.1-mini` | 11.86s (-26%) | 1,727 (-44%) | $0.01125 (-73%) | 102 (81.0%) | 7 | 17 | 87.3% |
| Short (≤20w) | `gpt-5.4-nano` | 11.32s (-29%) | 2,082 (-32%) | $0.00685 (-84%) | 97 (77.0%) | 21 | 8 | 85.7% |

Spot-checking generated contexts on the 22-page PDF confirmed the eval numbers:
- `claude-haiku-4-5` kept exact identifiers (`L8–L10`, `.claude/settings.local.json`) with zero filler.
- `gpt-4.1-mini` occasionally leaked meta-references (*"Excerpt 8 describes..."*) and lost recall on the multi-annex contract (`services_contract_8_annexes.pdf`: 8/21 vs 12/21).
- `gpt-5.4-nano` drifted off-subject on several chunks and tripled wrong answers (21 vs 7).

## Decision

1. **Tighten `ChunkContextGenerator::INSTRUCTIONS`** to request a single concise sentence (maximum 20 words).
2. **Keep `LlmModels::CONTEXT = "claude-haiku-4-5"`.**

## Consequences

- **Faster ingestion:** ~30% lower wall-clock time and ~31% fewer output tokens on multi-page PDFs, with zero schema failures.
- **Preserved quality:** Matches baseline answer accuracy (`105/126`) with fewer wrong answers (`7` vs `11`) and the best Recall@5 (`90.5%`) among short-prompt variants.
- **Cost trade-off:** Context generation runs once per uploaded document, so the difference vs `gpt-4.1-mini` is ~$0.025 per 22-page PDF. If ingestion volume grows to the point where cost outweighs ~3 pp of Recall@5, switching to `gpt-4.1-mini` (with `protocol: LlmModels::OPENAI_CHAT_PROTOCOL`) is a two-line change.
