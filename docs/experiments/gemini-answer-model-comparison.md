# Gemini answer model comparison

**Date:** 2026-12-16  
**Issue:** #317

## Goal

Find out whether switching `LlmModels::ANSWER` from Anthropic's `claude-haiku-4-5` ($1.00 / $5.00 per 1M tokens) to a paid-tier Gemini model (`gemini-2.5-flash`, `gemini-3.5-flash-lite`, or `gemini-3.8-flash`) lets us use the included $10/month Gemini API credits without losing answer quality or chat responsiveness.

## Short answer

**We kept `claude-haiku-4-5` for `LlmModels::ANSWER`.**

- **`gemini-2.5-flash`** is no longer available to new accounts and was skipped.
- **`gemini-3.8-flash`** failed the Phase 1 speed gate: nearly 2× slower than `claude-haiku-4-5` (+0.57 s to +0.78 s median) even with thinking disabled (`budget: 0`) or set to `effort: :low`.
- **`gemini-3.5-flash-lite`** (`effort: :minimal`) beat `claude-haiku-4-5` on speed (−27% median latency) and list-price cost (3.4× cheaper, plus covered by included credits), and had fewer wrong answers overall (7 vs. 10). However, it **failed Check 2** (no document > 10 pp below baseline) on two documents (`harvest_cooperative_history.pdf` −16.7 pp, `aurora_purifier_manual.pdf` −11.1 pp), and a targeted 180-call A/B stress test confirmed two grounding/discipline weaknesses typical of a Lite-tier model:
  - **Spurious language switching:** replied in Spanish to an English question (`hch-4`, mentioning "Cuevas") in 2/3 Phase 2 runs and 1/10 stress-test runs (`claude-haiku-4-5`: 0/13).
  - **Wrong-entity hallucination:** when given the reset instructions for the sibling **Aurora A200** (8 seconds) without the **Aurora A300** (10 seconds), `gemini-3.5-flash-lite` confidently fabricated an A300 answer citing 8 seconds **10/10 times**, whereas `claude-haiku-4-5` refused to answer **10/10 times**.

---

## Setup

All other pipeline roles stayed fixed across variants: `LlmModels::CONTEXT` (`claude-haiku-4-5`), `LlmModels::REWRITE` (`claude-haiku-4-5`), `LlmModels::SUMMARY` (`gpt-4.1-mini`), `LlmModels::EXTRACTION` (`gemini-3.1-flash-lite`), and `LlmModels::EMBEDDING` (`gemini-embedding-001` at 1,536 dimensions).

- **Phase 1 (latency screen):** 10 streaming calls per variant on `services_contract_8_annexes.pdf` using `QuestionAnswerer::SYSTEM_PROMPT` and `ANSWER_TEMPERATURE = 0.1`. Gate: median ≤ +0.3 s over baseline and no large P90/max spikes.
- **Phase 2 (full eval harness):** `bin/rake eval:run REPS=3` against `eval/questions.yml` (46 questions: 42 single-turn + 4 multi-turn across 8 English PDFs, 138 runs per variant). All 138/138 `AnswerConversationJob` durations and `[RubyLLM] chat` token counts captured cleanly from `log/development.log`.
- **Multilingual & streaming check:** 8 cases over `remote_work_policy.pdf` covering EN, ES, EU cross-lingual queries, short ES/EU multi-turn follow-ups, unanswerable ES/EU queries (no citations), and explicit language override.
- **Targeted A/B stress test:** 9 tricky cases × 10 reps × 2 models (180 calls) on identical retrieved chunks to isolate language discipline and sibling-entity disambiguation without retrieval variance.

---

## Results

### Phase 1 — Paid-tier latency screen (10 streaming calls)

| Model | TTFT med | TTFT P90 | Total med | Total P90 | Total max | Mean in | Mean out | Think | Advances? |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `claude-haiku-4-5` *(baseline)* | 0.58 s | 0.62 s | **0.76 s** | 0.83 s | 0.83 s | 1417 | 20 | 0 | Baseline |
| `gemini-3.5-flash-lite` (`effort: :minimal`) | **0.45 s** | **0.55 s** | **0.51 s** | **0.56 s** | **0.59 s** | 1367 | 10 | 0 | **YES** (−0.25 s) |
| `gemini-3.8-flash` (`budget: 0`) | 1.54 s | 1.64 s | 1.54 s | 1.64 s | 1.74 s | 1367 | 11 | 0 | NO (+0.78 s) |
| `gemini-3.8-flash` (`effort: :low`) | 1.32 s | 1.73 s | 1.33 s | 1.76 s | 2.05 s | 1367 | 11 | 0 | NO (+0.57 s) |
| `gemini-2.5-flash` | — | — | — | — | — | — | — | — | Unavailable |

Only `gemini-3.5-flash-lite` (`effort: :minimal`) advanced to Phase 2.

---

### Phase 2 — Full eval harness (`REPS=3`, 138 runs per model)

Sources: `gemini-eval-baseline-haiku45_2026-12-16T22-33-00Z.json` and `gemini-eval-35-flash-lite_2026-12-16T22-44-15Z.json`.

#### Quality per document

| Document | `claude-haiku-4-5` | `gemini-3.5-flash-lite` | Δ |
|---|---:|---:|---:|
| `services_contract_3_annexes.pdf` | 18/18 (100.0%) | 18/18 (100.0%) | 0.0 pp |
| `services_contract_8_annexes.pdf` | 13/27 (48.1%) | 16/27 (59.3%) | +11.1 pp |
| `travel_expense_policy.pdf` | 18/18 (100.0%) | 18/18 (100.0%) | 0.0 pp |
| `aurora_purifier_manual.pdf` | 18/18 (100.0%) | 16/18 (88.9%) | **−11.1 pp** |
| `remote_work_policy.pdf` | 17/18 (94.4%) | 17/18 (94.4%) | 0.0 pp |
| `harvest_cooperative_history.pdf` | 12/12 (100.0%) | 10/12 (83.3%) | **−16.7 pp** |
| `onboarding_checklists.pdf` | 12/12 (100.0%) | 12/12 (100.0%) | 0.0 pp |
| `rental_conditions_premises.pdf` | 15/15 (100.0%) | 15/15 (100.0%) | 0.0 pp |
| **Overall** | **123/138 (89.1%)** | **122/138 (88.4%)** | **−0.7 pp** |

- **Not found / Wrong / Timeout:** `5 / 10 / 0` (Haiku) → `9 / 7 / 0` (Gemini)
- **Recall@5:** `92.8%` → `94.2%` | **Multi-turn:** `8/12` → `9/12`

#### Latency (`AnswerConversationJob`, 138/138 calls) & cost per rep (46 questions)

| Metric | `claude-haiku-4-5` | `gemini-3.5-flash-lite` | Δ |
|---|---:|---:|---:|
| Mean / **Median (p50)** | 1.32 s / **1.25 s** | 0.99 s / **0.91 s** | **−0.34 s (−27%)** |
| **P90** / Max | **1.65 s** / 2.40 s | **1.27 s** / 2.18 s | **−0.38 s** |
| Mean input / output tokens | 1551.4 / 31.7 | 1481.7 / 20.9 | — |
| **List-price cost / rep** | **$0.079** ($1.00/$5.00) | **$0.023** ($0.30/$2.50) | **3.4× cheaper** (+ $10/mo credits) |

#### Five checks

| # | Check | Result | Detail |
|---|---|---|---|
| 1 | Overall correct rate ≤ 3 pp lower than baseline | **PASS** | −0.7 pp (88.4% vs. 89.1%) |
| 2 | No single document > 10 pp lower than baseline | **FAIL** | `harvest_cooperative_history.pdf` −16.7 pp; `aurora_purifier_manual.pdf` −11.1 pp |
| 3 | Wrong answer count not higher than baseline | **PASS** | 7 vs. 10 (−3) |
| 4 | Answer-role list-price cost per rep ≤ baseline | **PASS** | $0.023 vs. $0.079 (3.4× cheaper) |
| 5 | Speed: median ≤ +0.3 s & comparable P90/TTFT | **PASS** | Faster on p50 (−0.34 s), p90 (−0.38 s), max, and TTFT |

---

### Multilingual, streaming, and targeted A/B stress test

- **Multilingual & streaming (EN/ES/EU):** `gemini-3.5-flash-lite` streamed cleanly (TTFT 0.37–0.71 s) with valid citations and natural Spanish and Basque across single-turn, short multi-turn follow-ups, and unanswerable queries.
- **Language discipline (`lang-en-cuevas`, 10 reps):** On *"How much did the third mill in Cuevas cost?"*, `claude-haiku-4-5` answered in English **10/10**; `gemini-3.5-flash-lite` answered in English **9/10** and switched to Spanish **1/10** (*"El tercer molino en Cuevas costó 3,4 millones de euros [4]."*), confirming the 2/3 Phase 2 failure is a real recurring quirk (~10–20%).
- **Sibling-entity grounding (`disambig-a300-reset`, 10 reps):** Given chunks containing the **Aurora A200** reset procedure (8 seconds) without the **Aurora A300** (10 seconds):
  - `claude-haiku-4-5` correctly refused to answer **10/10 times**.
  - `gemini-3.5-flash-lite` fabricated an A300 answer using the A200's 8 seconds with a citation **10/10 times**.
- **Clean-context cases (10 reps each):** Both models scored 10/10 on `lang-en-benissa`, `lang-eu-cuevas`, `lang-es-aurora`, `disambig-a300-warranty`, and `disambig-travel-g2-hotel` (Gemini omitted a citation marker in 1/10 on another case).

---

## Technical notes

- In `ruby_llm` 2.2.3, `with_thinking(false)` raises `ArgumentError` for both `gemini-3.5-flash-lite` and `gemini-3.8-flash` (no off control in the model registry). Use `with_thinking(effort: :minimal)` for `gemini-3.5-flash-lite` and `with_thinking(budget: 0)` for `gemini-3.8-flash` to get 0 thinking tokens.
- At ~$0.0017 per question (~580 questions per $1), keeping `claude-haiku-4-5` for `LlmModels::ANSWER` is inexpensive while the $10/month Gemini credits are already used by `LlmModels::EXTRACTION` and `LlmModels::EMBEDDING`.
- Worth revisiting when a faster full-size Gemini Flash tier (matching Haiku's ~0.75 s streaming latency without Lite-tier grounding regressions) becomes available.
