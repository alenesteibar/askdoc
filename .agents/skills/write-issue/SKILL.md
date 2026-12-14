---
name: write-issue
description: >-
  Use this skill when the user wants to draft, plan, break down, or create one
  or more GitHub issues in this repository — especially issues intended for
  factory-run. Guides the agent through codebase research, a short clarifying
  interview, slicing large plans into independent issues, drafting in English
  with a plain-language summary up top, and publishing via gh only after approval.
---

# Write GitHub Issues

Turn a rough idea, bug report, or multi-step plan into one or more clear,
self-contained GitHub issues ready for `factory-run` (and easy for humans to scan).

## Core Rules

1. **Always write issues in English**, regardless of the language of the conversation.
2. **Self-contained body only:** `factory-run` reads only `title`, `body`, and `labels`
   (never comments). Everything needed to plan and implement must live in the issue body.
3. **Describe *what*, not a line-by-line *how*:** State the problem, expected behaviour,
   verifiable acceptance criteria, and out-of-scope boundaries. Leave the detailed
   implementation plan to `planner` when `factory-run` executes.
4. **Plain-language summary first:** Every issue starts with a short, jargon-free
   `## Summary` (2–4 lines or short bullets) so a reader immediately grasps what the
   issue is about before diving into technical details.
5. **Respect `factory/config.yml` boundaries:**
   - Never file a factory issue that requires editing `never_allowed` paths
     (`.claude/**`, `factory/**`); warn the user if the request touches them.
   - If the change requires touching `protected_paths` (`Gemfile`, `Gemfile.lock`,
     `.github/**`, `bin/ci`, etc.), tell the user and note whether the
     `factory:allow-protected` label is needed.
6. **Never create issues without explicit approval:** Always show the complete draft(s)
   and wait for the user's go-ahead before running `gh issue create`.

## Workflow

### Phase 1: Ground in the codebase first

Before asking the user anything:
1. Inspect the relevant files (models, controllers, services, jobs, views, specs) to
   verify how the app currently behaves and confirm any bug still exists.
2. Check open issues (`gh issue list --state open --limit 30 --json number,title,labels`)
   when duplicates or dependencies are possible.
3. Check available labels (`gh label list --limit 50`) before suggesting labels.

### Phase 2: Short interview

Ask only what the codebase cannot answer, in 1–2 concise rounds (never an interrogation):
- Ambiguous behaviour or edge cases (e.g., error handling, UI feedback, permissions).
- Scope boundaries (what should explicitly stay out of scope).
- For larger ideas: whether to split into multiple small, independent issues and in
  what order.
- Special factory labels if relevant (`qa:skip`, `qa:force`, `factory:allow-protected`).

If the request is already completely clear after Phase 1, skip straight to Phase 3.

### Phase 3: Draft and review

- **Single issue:** Show the full draft (title, labels, and markdown body).
- **Multi-issue plan:** First present a concise breakdown (order, title, 1-line summary,
  dependencies, labels) so the user can adjust the slicing. Once agreed, show the full
  draft for each issue.

Before presenting any draft, sanity-check it against `factory-run`:
- Could `planner` stop with `STOP_NEEDS_CLARIFICATION` or `STOP_NOT_REPRODUCIBLE`?
  If yes, tighten the wording or verify against the code.
- Is the title concise and imperative (e.g. `Reject PDFs with more than 100 pages on upload`)?
- Are all referenced file paths and symbol names verified in the current repo?
- Are all proposed labels valid in GitHub?

### Phase 4: Publish to GitHub

Only after the user explicitly approves:
1. Create issues **in dependency order** so later issues can link the real `#<number>`
   of earlier issues in `## Depends on`.
2. Use `gh issue create` with `--body-file -` and a single-quoted heredoc to avoid
   shell-escaping issues:

   ```bash
   gh issue create \
     --title "<imperative title>" \
     --label "<label1>" \
     --body-file - <<'EOF'
   <issue body>
   EOF
   ```

3. Report the created issue numbers and URLs back to the user.

## Issue Template

Adapt headings lightly when needed (e.g. `## Context` instead of `## Problem` for a
pure enhancement), and omit `## Depends on` when there are no dependencies.

```markdown
## Summary
<2-4 lines or 2-3 short bullets in plain, non-technical language explaining what this
change does and why it matters. Readable in 5 seconds.>

## Depends on
- #<issue-number>

## Problem
<Factual description of the current behaviour or gap, citing verified file paths and
symbol names where helpful.>

## Expected behaviour
- <Clear, concrete behavioural requirement>
- <Edge case / error handling requirement>

## Acceptance criteria
- <Verifiable condition 1>
- <Verifiable condition 2>
- Specs cover the new behaviour and edge cases, and `docker compose exec -T web bin/ci` passes.

## Out of scope
- <Thing explicitly excluded to prevent scope creep>
```
