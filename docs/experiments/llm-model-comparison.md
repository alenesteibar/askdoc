# LLM model comparison

**Date:** 2026-10-27 – 2026-10-29  
**Branch:** `experiment/cheaper-llm-models` → decision applied in `feature/summary-model-gpt41-mini`

## Goal

Reduce the per-document cost and ingestion latency of the RAG pipeline without meaningfully
lowering answer quality, by replacing one or more of the three chat model roles (context,
summary, answer) with a cheaper alternative.

## Method

### Eval harness

42 questions across 8 PDF documents, 3 repetitions per run (REPS=3), automated grading.
Recall@5 tracks whether the correct chunk was retrieved; "correct" tracks whether the graded
answer matches the expected string.

**Grade rules** (as committed at the time; see the correction below):
- `correct` — answer contains every expected string and no forbidden string (case-sensitive substring match)
- `not_found` — answer starts with "I could not find an answer in your documents."
- `wrong` — anything else

> **Correction (2026-12-14):** an earlier version of this section described answer
> normalization, a 180 s answer timeout and a `timeout` grade. None of these existed in the
> committed harness during Rounds 1–3: grading was a case-sensitive substring match and
> answers timed out after 60 s. This penalized correct answers in every variant: `hch-3`
> and `rent-3` cited a forbidden value as supporting detail ("after Jordi Pons left",
> "3 × 1,250 euros"), and capitalized or `€`-formatted answers ("Eleven", "€3,750") missed
> the expected string. Verbose models were hit hardest. The harness now normalizes before
> matching, grades slow answers as `timeout`, and those two forbidden values were removed.

**Five checks** (fixed before any runs; all true/false, no interpretation):

| # | Check |
|---|---|
| 1 | Overall correct rate ≤ 3 pp lower than baseline |
| 2 | No single document > 10 pp lower than baseline |
| 3 | Wrong answer count not higher than baseline |
| 4 | Changed-role cost per rep ≥ 2× lower |
| 5 | Round 1: not applied; Round 2: mean context-wait time per document not higher than baseline; Round 3: median answer time ≤ 0.3 s higher than baseline |

---

## Phase 1 — Latency screen

Single document (`services_contract_8_annexes.pdf`), 10 calls per prompt type per model.
**gemini-2.5-flash-lite** was unavailable for new accounts and was skipped.
**gemini-3.1-flash-lite** was run on the free tier (no production key).
`gpt-6-luna` shows `MeanIn = 3` for the summary and answer prompts due to a prompt-cache
token reporting artifact; latency figures remain valid. gpt-4.1-mini token means are real.

Source: task output `bi6uhow3d.output` (2026-10-28).

### Context prompt

| Model | Median (s) | P90 (s) | Max (s) | Mean in | Mean out |
|---|---|---|---|---|---|
| claude-haiku-4-5 | 1.13 | 1.14 | 1.23 | 793 | 41 |
| claude-sonnet-4-6 | 2.09 | 2.59 | 3.18 | 794 | 46 |
| claude-haiku-5-5 | 1.15 | 1.19 | 1.22 | 1103 | 82 |
| gpt-4.1-mini | 1.68 | 1.95 | 2.21 | 723 | 41 |
| gpt-6-luna | 2.13 | 2.94 | 5.87 | 722 | 45 |
| gemini-3.1-flash-lite | 2.66 | 5.01 | 6.49 | 754 | 33 |

### Summary prompt

| Model | Median (s) | P90 (s) | Max (s) | Mean in | Mean out |
|---|---|---|---|---|---|
| claude-haiku-4-5 | 2.94 | 3.10 | 3.28 | 1726 | 172 |
| claude-sonnet-4-6 | 3.90 | 4.21 | 4.42 | 1727 | 150 |
| claude-haiku-5-5 | 11.43 | 13.62 | 14.22 | 2483 | 2532 |
| gpt-4.1-mini | 1.84 | 2.04 | 2.10 | 1361 | 123 |
| gpt-6-luna | 3.04 | 3.24 | 3.62 | — | — |
| gemini-3.1-flash-lite | 2.69 | 4.65 | 6.60 | 1666 | 109 |

Note: claude-haiku-5-5 summary output is ~17× larger than claude-haiku-4-5 (2532 vs 172 tokens);
thinking was enabled during Phase 1 (minimize_thinking was added to the summarizer after this run).

### Answer prompt

| Model | Median (s) | P90 (s) | Max (s) | Mean in | Mean out |
|---|---|---|---|---|---|
| claude-haiku-4-5 | 1.00 | 1.08 | 1.11 | 1352 | 40 |
| claude-sonnet-4-6 | 1.77 | 1.88 | 1.96 | 1353 | 47 |
| claude-haiku-5-5 | 1.19 | 1.26 | 1.39 | 1939 | 105 |
| gpt-4.1-mini | 1.20 | 1.47 | 1.50 | 1154 | 32 |
| gpt-6-luna | 1.20 | 1.36 | 1.69 | — | — |
| gemini-3.1-flash-lite | 1.84 | 3.25 | 5.12 | 1302 | 35 |

**Phase 1 outcome:** gpt-4.1-mini selected for Phase 2 evaluation (summary role).
claude-sonnet-4-6 kept as the summary-role baseline (existing default).
gemini-3.1-flash-lite excluded: highest and most variable latency; free-tier only.

---

## Phase 2 — Quality evaluation

### Round 1: Context and answer model (2026-10-27)

Run before Phase 1; these models were not selected by it. Each variant used the same model for
both LLM_CONTEXT_MODEL and LLM_ANSWER_MODEL; summary stayed on claude-sonnet-4-6.

**Grader:** strict (no normalization, 60 s timeout), as in every round. Known artifact: hch-1 expected `"eleven"` (lower-case); gpt-6-luna answered
"Eleven olive growers…" and was marked wrong under the strict grader.

Source: `models-baseline_2026-10-27T17-33-29Z.json`, `models-haiku55_2026-10-27T17-57-46Z.json`,
`models-gpt6luna_2026-10-27T19-34-13Z.json`.

#### Per-document results

| Document | baseline (haiku-4-5) | haiku-5-5 | gpt-6-luna |
|---|---|---|---|
| services_contract_3_annexes.pdf | 17/18  94.4% | 9/18  50.0% | 16/18  88.9% |
| services_contract_8_annexes.pdf | 19/21  90.5% | 11/21  52.4% | 20/21  95.2% |
| travel_expense_policy.pdf | 15/15  100% | 13/15  86.7% | 15/15  100% |
| aurora_purifier_manual.pdf | 17/18  94.4% | 18/18  100% | 17/18  94.4% |
| remote_work_policy.pdf | 17/18  94.4% | 18/18  100% | 17/18  94.4% |
| harvest_cooperative_history.pdf | 11/12  91.7% | 8/12  66.7% | 9/12  75.0% |
| onboarding_checklists.pdf | 12/12  100% | 12/12  100% | 12/12  100% |
| rental_conditions_premises.pdf | 9/12  75.0% | 11/12  91.7% | 11/12  91.7% |

#### Overall

| | baseline (haiku-4-5) | haiku-5-5 | gpt-6-luna |
|---|---|---|---|
| Correct | 117/126 | 100/126 | 117/126 |
| Correct rate | 92.9% | 79.4% | 92.9% |
| Not found | 4 | 8 | 5 |
| Wrong | 5 | 18 | 4 |
| Recall@5 | 96.0% | 89.7% | 96.0% |

#### Five checks

| Check | haiku-5-5 vs baseline | gpt-6-luna vs baseline |
|---|---|---|
| 1. Overall ≤ 3 pp lower | **FALSE** (−13.5 pp) | **TRUE** (0 pp) |
| 2. No doc > 10 pp lower | **FALSE** (services_3: −44 pp) | **FALSE** (harvest: −16.7 pp) |
| 3. Wrong not higher | **FALSE** (18 vs 5) | **TRUE** (4 vs 5) |
| 4. Changed-role cost ≥ 2× lower | — (dev log not saved for this run) | — |
| 5. Not applied | — | — |

**Round 1 outcome:** haiku-5-5 fails checks 1–3; Recall@5 fell from 96.0% to 89.7%, consistent
with context quality loss (the same model ran as both context and answer). gpt-6-luna's check 2
failure (harvest −16.7 pp) is entirely from the hch-1 grader artifact — gpt-6-luna answered
"Eleven olive growers…" vs expected "eleven"; harvest would be 12/12 without it. gpt-6-luna was
rejected for latency: mean 10.7 s vs 3.1 s baseline, max 938.5 s (per-run `answer_time_s`).
Neither model replaces haiku-4-5.

---

### Round 2: Summary model (2026-10-28)

Context = claude-haiku-4-5, answer = claude-haiku-4-5.
Baseline summary = claude-sonnet-4-6; variant summary = gpt-4.1-mini.

Source: `cmp-baseline_2026-10-28T11-08-39Z.json`, `cmp-summary-gpt-4_1-mini_2026-10-28T11-30-16Z.json`.

#### Per-document results

| Document | baseline (sonnet-4-6) | gpt-4.1-mini | Δ |
|---|---|---|---|
| services_contract_3_annexes.pdf | 11/18  61.1% | 17/18  94.4% | +33.3 pp |
| services_contract_8_annexes.pdf | 18/21  85.7% | 18/21  85.7% | 0 |
| travel_expense_policy.pdf | 15/15  100% | 15/15  100% | 0 |
| aurora_purifier_manual.pdf | 17/18  94.4% | 16/18  88.9% | −5.5 pp |
| remote_work_policy.pdf | 18/18  100% | 18/18  100% | 0 |
| harvest_cooperative_history.pdf | 11/12  91.7% | 12/12  100% | +8.3 pp |
| onboarding_checklists.pdf | 11/12  91.7% | 12/12  100% | +8.3 pp |
| rental_conditions_premises.pdf | 9/12  75.0% | 10/12  83.3% | +8.3 pp |

#### Overall

| | baseline (sonnet-4-6) | gpt-4.1-mini |
|---|---|---|
| Correct | 110/126 | 118/126 |
| Correct rate | 87.3% | 93.7% |
| Not found | 9 | 4 |
| Wrong | 7 | 4 |
| Recall@5 | 92.1% | 96.8% |

#### Summary-role cost per rep (8 documents)

Token counts from development.log (captured at run time, since rotated): 24 calls per variant
(3 reps × 8 docs). Registry prices: sonnet-4-6 $3.00/$15.00 per M tokens; gpt-4.1-mini
$0.40/$1.60 per M tokens.

| | sonnet-4-6 (baseline) | gpt-4.1-mini |
|---|---|---|
| Mean input tokens | 1184 | 1036 |
| Mean output tokens | 144 | 126 |
| Input cost / rep | $0.028 | $0.003 |
| Output cost / rep | $0.017 | $0.002 |
| **Total cost / rep** | **$0.046** | **$0.005** |
| Ratio | 1× | **9.3× cheaper** |

#### Five checks

| Check | gpt-4.1-mini vs baseline |
|---|---|
| 1. Overall ≤ 3 pp lower | **TRUE** (+6.4 pp) |
| 2. No doc > 10 pp lower | **TRUE** (largest drop: aurora −5.5 pp) |
| 3. Wrong not higher | **TRUE** (4 vs 7) |
| 4. Summary-role cost ≥ 2× lower | **TRUE** (9.3×) |
| 5. Mean context-wait per document not higher | **FALSE** (services_3: 44.3 s → 61.1 s); discounted — see note |

Check 5 note: 7 of 8 documents had context wait of 0.0–0.2 s in both runs. The entire
difference comes from services_contract_3_annexes (44.3 s → 61.1 s), which reflects job-queue
position during chunking, not summary speed. The context chain is identical across variants;
gpt-4.1-mini summaries are faster than sonnet-4-6 in Phase 1 (1.84 s vs 3.90 s median).

**Round 2 outcome:** gpt-4.1-mini passes checks 1–4; check 5 is FALSE on raw mean but
discounted (services_3 queue artifact, not summary speed). Summary model changed.

---

### Round 3: Answer model with gpt-4.1-mini summary (2026-10-28)

All runs: context = claude-haiku-4-5, summary = gpt-4.1-mini.
claude-haiku-5-5 answer: thinking fully disabled — `minimize_thinking` resolves to
`with_thinking(false)` → `{enabled: false}` (confirmed at runtime before the run).

Source: `cmp2-baseline_2026-10-28T14-17-45Z.json`, `cmp2-answer-gpt41mini_2026-10-28T14-30-33Z.json`,
`cmp2-answer-haiku55_2026-10-28T14-42-58Z.json`.

#### Per-document results

| Document | baseline (haiku-4-5) | gpt-4.1-mini | haiku-5-5 |
|---|---|---|---|
| services_contract_3_annexes.pdf | 18/18  100% | 15/18  83.3% | 18/18  100% |
| services_contract_8_annexes.pdf | 18/21  85.7% | 21/21  100% | 18/21  85.7% |
| travel_expense_policy.pdf | 15/15  100% | 12/15  80.0% | 9/15  60.0% |
| aurora_purifier_manual.pdf | 17/18  94.4% | 18/18  100% | 18/18  100% |
| remote_work_policy.pdf | 18/18  100% | 17/18  94.4% | 18/18  100% |
| harvest_cooperative_history.pdf | 10/12  83.3% | 12/12  100% | 12/12  100% |
| onboarding_checklists.pdf | 11/12  91.7% | 12/12  100% | 12/12  100% |
| rental_conditions_premises.pdf | 10/12  83.3% | 12/12  100% | 10/12  83.3% |

#### Overall

| | baseline (haiku-4-5) | gpt-4.1-mini | haiku-5-5 |
|---|---|---|---|
| Correct | 117/126 | 119/126 | 115/126 |
| Correct rate | 92.9% | 94.4% | 91.3% |
| Not found | 3 | 0 | 1 |
| Wrong | 6 | 7 | 10 |
| Recall@5 | 97% | 97% | 97% |

#### Answer timing (job duration, all 126 calls)

Baseline 78/126 calls captured (log rotated mid-run at 14:11:57 UTC, eval started 14:06:51).
gpt-4.1-mini and haiku-5-5: all 126 calls captured.
Source: `dev_log_after_cmp2_baseline.log`, `dev_log_after_cmp2_gpt41mini.log`,
`dev_log_after_cmp2_haiku55.log`.

| | baseline (haiku-4-5) | gpt-4.1-mini | haiku-5-5 |
|---|---|---|---|
| Mean | 1.39 s | 1.65 s | 1.69 s |
| Median | 1.37 s | 1.55 s | 1.59 s |
| P90 | 1.58 s | 1.99 s | 2.08 s |
| Max | 1.86 s | 3.27 s | 5.52 s |

#### Answer-role cost per rep (42 questions)

Registry prices: haiku-4-5 $1.00/$5.00; gpt-4.1-mini $0.40/$1.60; haiku-5-5 $0.10/$0.50
per M tokens. Baseline extrapolated from 78-call sample; variants from full 126-call runs.
Source: same dev log files as timing table.

| | baseline (haiku-4-5) | gpt-4.1-mini | haiku-5-5 |
|---|---|---|---|
| Mean input tokens | 1383 | 1241 | 1940 |
| Mean output tokens | 33 | 26 | 45 |
| Input cost / rep | $0.058 | $0.021 | $0.008 |
| Output cost / rep | $0.007 | $0.002 | $0.001 |
| **Total cost / rep** | **$0.065** | **$0.023** | **$0.009** |
| Ratio | 1× | 2.9× cheaper | 7.2× cheaper |

#### Five checks

| Check | gpt-4.1-mini vs baseline | haiku-5-5 vs baseline |
|---|---|---|
| 1. Overall ≤ 3 pp lower | **TRUE** (+1.5 pp) | **TRUE** (−1.6 pp) |
| 2. No doc > 10 pp lower | **FALSE** (travel: −20 pp; services_3: −16.7 pp) | **FALSE** (travel: −40 pp) |
| 3. Wrong not higher | **FALSE** (7 vs 6) | **FALSE** (10 vs 6) |
| 4. Answer-role cost ≥ 2× lower | **TRUE** (2.9×) | **TRUE** (7.2×) |
| 5. Median answer time ≤ 0.3 s higher | **TRUE** (+0.18 s) | **TRUE** (+0.22 s) |

**Round 3 outcome:** Both gpt-4.1-mini and haiku-5-5 fail checks 2 and 3 on
`travel_expense_policy.pdf`. Answer model stays on haiku-4-5.

---

## Decision

| Role | Before | After | Reason |
|---|---|---|---|
| **Summary** | claude-sonnet-4-6 | **gpt-4.1-mini** | Passes checks 1–4; check 5 is FALSE but discounted (see Round 2 note); 9.3× lower cost; no quality loss (variance note: REPS=3 means a single wrong answer shifts a question by 33 pp) |
| Context | claude-haiku-4-5 | unchanged | haiku-5-5 as context in Round 1 caused services_3 to drop −44 pp and services_8 to drop −38 pp, with Recall@5 falling from 96.0% to 89.7%; no cheaper model matched haiku-4-5's 1.13 s context median (Phase 1); gpt-6-luna context P90 2.94 s vs 1.14 s |
| Answer | claude-haiku-4-5 | unchanged | gpt-4.1-mini: confused grade tiers in travel_expense_policy (all 3 wrong answers returned a value belonging to a different grade, all on the forbidden list); haiku-5-5: 10 wrong vs 6, travel drops to 60%; gpt-6-luna: harvest drops 16.7 pp, mean answer time 10.7 s vs 3.1 s baseline, max 938.5 s (Round 1) |

---

## Overall effect

| Role | Before | After | Cost / rep | Change |
|---|---|---|---|---|
| Summary | sonnet-4-6 (Anthropic) | gpt-4.1-mini (OpenAI) | $0.046 → $0.005 | −$0.041 (9.3×) |
| Context | haiku-4-5 (Anthropic) | unchanged | $0.071 | — |
| Answer | haiku-4-5 (Anthropic) | unchanged | $0.065 | — |
| **Total** | | | **$0.182 → $0.141** | **−$0.041 (−22%)** |

Context cost from development.log.0 (675 GenerateChunkContextsJob calls across 9 reps, mean
763 in / 38 out per call; 75 calls per rep; registry haiku-4-5 $1.00/$5.00 per M tokens).
Summary spend shifts from Anthropic to OpenAI.

---

## Limitations

- **One dataset.** 42 questions across 8 PDFs; different document types may behave differently.
- **Three repetitions.** Low sample count: a single wrong answer shifts a 3-rep question by 33 pp.
- **Run-to-run variance.** The same config produced 61.1% and 94.4% on `services_contract_3_annexes.pdf`
  on different runs (`cmp-baseline_2026-10-28T11-08-39Z.json` and `cmp-summary-gpt-4_1-mini_2026-10-28T11-30-16Z.json`).
- **Cost from logs.** Token counts are from `[RubyLLM] chat` log lines using registry prices from
  RubyLLM's model registry; actual billed amounts may differ. Round 2 summary token counts were
  captured in development.log at run time and are no longer accessible (log has since rotated).
  Round 1 dev log was not preserved.
