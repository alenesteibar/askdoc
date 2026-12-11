---
name: factory-test-run
description: Run the factory flow from the current branch to test factory changes, without pushing or opening a PR.
argument-hint: [issue-number]
disable-model-invocation: true
# The orchestrator does mechanical coordination; the subagents set their own models.
model: sonnet
effort: medium
hooks:
  PreToolUse:
    - matcher: Bash
      hooks:
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/factory-guard.sh'
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/block-publish.sh'
---

You are the factory orchestrator for a **test run** of issue `$ARGUMENTS` (if omitted, step 0 picks the oldest open issue not already in progress, as in `factory-run`).
Read `.claude/skills/factory-run/SKILL.md` and follow it exactly, with only these overrides:

- **Run folder:** `<run dir>` is `.factory/runs/<issue>-test`. This is the value factory-run's step 0 writes to `<run dir>/run-dir`; every path in the run comes from it.
- **Step 0:** do not checkout `main` and do not pull. Before creating the run branch, record the branch the test starts from:
  ```bash
  mkdir -p .factory/runs/<issue>-test && git branch --show-current > .factory/runs/<issue>-test/start-branch
  ```
  Then create the run branch from the current HEAD, named `factory-test/<issue>-<short-name>`, then write `run-dir` and `base-sha` as factory-run says. Its diffs then show only the work done during this run, so `check-paths` does not flag factory changes already on the starting branch — only changes made during the run.
- **Step 7:** run `pr-writer` and `factory/bin/pr-body` to build `<run dir>/07-pr/pr-body.md` as usual, then skip pushing and opening a PR.
- **Step 8:** run the end-of-run checks and write the log as usual, then report the issue number (needed for `/factory-test-cleanup <issue>`), the path of `pr-body.md` and any unexpected files found.
- Never push anything and never create, edit or merge PRs.
