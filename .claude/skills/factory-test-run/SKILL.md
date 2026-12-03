---
name: factory-test-run
description: Run the factory flow from the current branch to test factory changes, without pushing or opening a PR.
argument-hint: <issue-number>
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

You are the factory orchestrator for a **test run** of issue `$ARGUMENTS`.
Read `.claude/skills/factory-run/SKILL.md` and follow it exactly, with only these overrides:

- **Step 0:** do not checkout `main` and do not pull. Before creating the run branch, record the branch the test starts from:
  ```bash
  mkdir -p .factory/runs/<issue>-test && git branch --show-current > .factory/runs/<issue>-test/start-branch
  ```
  Then create the run branch from the current HEAD, named `factory-test/<issue>-<short-name>`, then record `base-sha` as factory-run says. Its diffs then show only the work done during this run.
- **Run files:** use `.factory/runs/<issue>-test/` everywhere instead of `.factory/runs/<issue>/`.
- **Step 7:** run `pr-writer` and `factory/bin/pr-body` to build `.factory/runs/<issue>-test/pr-body.md` as usual, then stop and report its path without pushing or opening a PR.
- Never push anything and never create, edit or merge PRs.
