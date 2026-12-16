# Gemini answer model comparison

**Date:** 2026-12-16  
**Issue:** #317

## Goal

Find out whether we can switch the chat answer model (`LlmModels::ANSWER`) from Anthropic's `claude-haiku-4-5` to a paid-tier Gemini model (`gemini-2.5-flash`, `gemini-3.5-flash-lite`, or `gemini-3.8-flash`) so answers run on our included $10/month Gemini credits — without making answers slower or less reliable.

## Short answer

**We kept `claude-haiku-4-5` for chat answers.**

- **`gemini-2.5-flash`** is no longer available to new accounts, so we could not test it.
- **`gemini-3.8-flash`** was almost twice as slow as `claude-haiku-4-5` (around 1.5 s vs. 0.76 s), even with thinking turned off or set to low, so it did not pass the speed check.
- **`gemini-3.5-flash-lite`** was clearly faster (27% quicker) and cheaper (3.4× less at list price, and effectively free with our monthly credits), and its overall score was almost identical to Haiku (122/138 vs. 123/138). However, it failed our per-document quality check and showed two reliability problems in follow-up tests:
  - **Mixing up the language:** on an English question about an English document that mentioned a Spanish town (*"Cuevas"*), Gemini answered in Spanish 2 out of 3 times in the main eval and 1 out of 10 times in a repeat test. Haiku answered in English every single time.
  - **Making up answers from a similar product:** when asked how long to hold the reset button on the **Aurora A300**, if the excerpts only had the instructions for the **Aurora A200** (8 seconds instead of 10), Haiku realized the A300 wasn't there and said it couldn't find the answer **10 out of 10 times**. Gemini confidently gave the A200's 8 seconds as if it were the A300 **10 out of 10 times**.

---

## Setup

Every other part of the pipeline stayed the same: `claude-haiku-4-5` for chunk context and follow-up query rewriting, `gpt-4.1-mini` for summaries, `gemini-3.1-flash-lite` for PDF extraction, and `gemini-embedding-001` (1,536 dimensions) for embeddings.

- **Phase 1 — Speed check:** 10 streaming answer calls per model on `services_contract_8_annexes.pdf`. A model only moved on if its median time was within +0.3 s of Haiku with no big slow spikes.
- **Phase 2 — Full eval:** `bin/rake eval:run REPS=3` on `eval/questions.yml` (46 questions across 8 English PDFs, including 4 multi-turn conversations — 138 runs per model). Timing and token counts were collected from `log/development.log` for all 138 runs.
- **Spanish and Basque check:** 8 streaming cases on `remote_work_policy.pdf` testing English, Spanish, and Basque questions, short follow-ups, unanswerable questions (making sure no citations are added), and explicit language requests.
- **Targeted repeat test:** 9 tricky questions repeated 10 times each for both models (180 calls total), using the exact same excerpts so search differences couldn't skew the comparison.

---

## Results

### Phase 1 — Speed check (10 streaming calls)

| Model | First token (med / P90) | Total time (med / P90 / max) | Mean in / out tokens | Thinking tokens | Moves to Phase 2? |
|---|---:|---:|---:|---:|---|
| `claude-haiku-4-5` *(current)* | 0.58 s / 0.62 s | **0.76 s** / 0.83 s / 0.83 s | 1417 / 20 | 0 | Baseline |
| `gemini-3.5-flash-lite` (`effort: :minimal`) | **0.45 s** / **0.55 s** | **0.51 s** / **0.56 s** / **0.59 s** | 1367 / 10 | 0 | **Yes** (−0.25 s) |
| `gemini-3.8-flash` (`budget: 0`) | 1.54 s / 1.64 s | 1.54 s / 1.64 s / 1.74 s | 1367 / 11 | 0 | No (+0.78 s) |
| `gemini-3.8-flash` (`effort: :low`) | 1.32 s / 1.73 s | 1.33 s / 1.76 s / 2.05 s | 1367 / 11 | 0 | No (+0.57 s) |
| `gemini-2.5-flash` | — | — | — | — | Unavailable |

Only `gemini-3.5-flash-lite` passed the speed check.

---

### Phase 2 — Full eval (`REPS=3`, 138 runs per model)

Sources: `gemini-eval-baseline-haiku45_2026-12-16T22-33-00Z.json` and `gemini-eval-35-flash-lite_2026-12-16T22-44-15Z.json`.

#### Quality per document

| Document | `claude-haiku-4-5` | `gemini-3.5-flash-lite` | Difference |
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

#### Speed (`AnswerConversationJob`, all 138 calls) and cost per rep (46 questions)

| Metric | `claude-haiku-4-5` | `gemini-3.5-flash-lite` | Difference |
|---|---:|---:|---:|
| Mean / **Median (p50)** | 1.32 s / **1.25 s** | 0.99 s / **0.91 s** | **−0.34 s (27% faster)** |
| **P90** / Max | **1.65 s** / 2.40 s | **1.27 s** / 2.18 s | **−0.38 s** |
| Mean input / output tokens | 1551.4 / 31.7 | 1481.7 / 20.9 | — |
| **List-price cost / rep** | **$0.079** ($1.00/$5.00) | **$0.023** ($0.30/$2.50) | **3.4× cheaper** (+ $10/mo credits) |

#### Five checks

| # | Check | Result | Detail |
|---|---|---|---|
| 1 | Overall score within 3 pp of Haiku | **PASS** | −0.7 pp (88.4% vs. 89.1%) |
| 2 | No single document > 10 pp below Haiku | **FAIL** | `harvest_cooperative_history.pdf` −16.7 pp; `aurora_purifier_manual.pdf` −11.1 pp |
| 3 | No more wrong answers than Haiku | **PASS** | 7 vs. 10 (−3) |
| 4 | Cost per rep ≤ Haiku | **PASS** | $0.023 vs. $0.079 (3.4× cheaper) |
| 5 | Speed within +0.3 s of Haiku, no spikes | **PASS** | Faster across the board (p50, p90, max, and first token) |

---

### Follow-up checks (Spanish/Basque and 180-call repeat test)

- **Spanish, Basque, and streaming:** `gemini-3.5-flash-lite` streamed smoothly (0.37–0.71 s to first token), formatted citations properly, and wrote natural Spanish and Basque on single-turn questions, short follow-ups, and unanswerable questions.
- **Language mix-up (`hch-4`, 10 repeats):** On *"How much did the third mill in Cuevas cost?"*, Haiku answered in English **10/10** times. Gemini answered in English **9/10** times and switched to Spanish **1/10** (*"El tercer molino en Cuevas costó 3,4 millones de euros [4]."*), confirming the 2/3 Phase 2 slip is a real recurring issue (~10–20%).
- **Wrong-product trap (`disambig-a300-reset`, 10 repeats):** When asked about the **Aurora A300** reset button while the excerpts only described the **Aurora A200** (8 seconds):
  - `claude-haiku-4-5` noticed the mismatch and said it couldn't find the answer **10/10 times**.
  - `gemini-3.5-flash-lite` gave the A200's 8 seconds as if it were the A300, with a citation, **10/10 times**.
- **Straightforward cases (10 repeats each):** Both models scored 10/10 on the remaining English, Spanish, and Basque questions when the right excerpt was clearly present (Gemini missed a citation once in another case).

---

## Technical notes

- In `ruby_llm` 2.2.3, `with_thinking(false)` raises `ArgumentError` for `gemini-3.5-flash-lite` and `gemini-3.8-flash`. To keep thinking tokens at 0, use `with_thinking(effort: :minimal)` on `gemini-3.5-flash-lite` and `with_thinking(budget: 0)` on `gemini-3.8-flash`.
- At ~$0.0017 per question (~580 questions per $1), keeping `claude-haiku-4-5` for answers is inexpensive, and we are already using the $10/month Gemini credits for PDF extraction (`gemini-3.1-flash-lite`) and embeddings (`gemini-embedding-001`).
- Worth testing again when a faster full-size Gemini Flash model arrives that matches Haiku's ~0.75 s speed without Lite-model slips.
