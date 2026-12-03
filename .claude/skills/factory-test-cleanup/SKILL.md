---
name: factory-test-cleanup
description: Remove everything a /factory-test-run left behind for an issue.
argument-hint: <issue-number>
disable-model-invocation: true
# The orchestrator does mechanical coordination; the subagents set their own models.
model: sonnet
effort: low
hooks:
  PreToolUse:
    - matcher: Bash
      hooks:
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/factory-guard.sh'
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/block-publish.sh'
---

You clean up after a `/factory-test-run` of issue `$ARGUMENTS`.
Never push, never call `gh`, and never touch production. Run Rails commands only in the existing containers with `docker compose exec -T web ...`; never create new containers.

Run these steps in order:

## 1. Find the start branch
Read `.factory/runs/<issue>-test/start-branch`. If it is missing or empty, ask the user which branch to return to.

## 2. Handle uncommitted changes
Run `git status`. If there are uncommitted changes, list them and ask the user which files to discard.
Discard only the files the user confirms, one path at a time:
```bash
git checkout -- <file>
```
Never discard anything else. Changes the user keeps come along to the start branch.

## 3. Return to the start branch
```bash
git checkout <start-branch>
```

## 4. Delete local test branches
List them, then delete each one:
```bash
git branch --list 'factory-test/<issue>-*'
git branch -D <branch>
```

## 5. Check the remote
```bash
git ls-remote --heads origin 'factory-test/<issue>-*'
```
If it lists any branch, do **not** delete it. Report it as a problem with the test skill, because test runs must never push.

## 6. Remove local QA test data
Delete the QA users of this issue from the **local development** database only. `destroy_all` also removes their records through the model associations:
```bash
docker compose exec -T web bin/rails runner 'abort "Refusing outside development" unless Rails.env.development?; users = User.where("email LIKE ?", "qa-<issue>-%@example.com"); puts users.pluck(:email); users.destroy_all'
```

## 7. Delete the run folder and empty Playwright output
```bash
rm -r .factory/runs/<issue>-test/
find .factory/playwright -mindepth 1 -delete 2>/dev/null || true
```

## 8. Report
Tell the user:
- The branch you returned to
- The local branches deleted
- Any remote `factory-test/<issue>-*` branches found (as a problem)
- The files discarded
- The test users deleted
- Whether the run folder was deleted and `.factory/playwright/` was emptied
- The final `git status`
