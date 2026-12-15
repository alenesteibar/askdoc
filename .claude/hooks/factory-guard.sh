#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# True when the text after `gh` starts an allowed call.
allowed_gh_call() {
  [[ "$1" =~ ^[[:blank:]]*(issue[[:blank:]]+view|pr[[:blank:]]+create)([^[:alnum:]_.-]|$) ]] || issue_number_list "$1"
}

# Allow only `gh issue view`, `gh issue list --json number`, and `gh pr create`; block every other `gh` command.
rest="$cmd"
while [[ "$rest" =~ $GH_PATTERN ]]; do
  delim="${BASH_REMATCH[2]}"
  after="${rest#*"${BASH_REMATCH[0]}"}"
  if [[ "$delim" != [[:blank:]] ]] || ! allowed_gh_call "$after"; then
    echo "BLOCKED: factory-run only allows 'gh issue view', 'gh issue list --json number', and 'gh pr create'." >&2
    exit 2
  fi
  rest="$after"
done

# Check each `git push` command up to the next command separator so later commands
# (e.g. `&& gh pr create --base main`) do not trigger push rules.
rest="$cmd"
push_stops=$';&|\n`)'
while [[ "$rest" =~ ${GIT_PREFIX}push([[:space:]]|$) ]]; do
  after="${rest#*"${BASH_REMATCH[0]}"}"
  args="${after%%[$push_stops]*}"
  # Block force pushes (flags, combined short flags like -fu, or +refspec).
  if [[ " $args" =~ [[:space:]]((--force|--force-with-lease|--force-if-includes|-[[:alpha:]]*f[[:alpha:]]*)([^[:alnum:]_.-]|$)|\+) ]]; then
    echo "BLOCKED: factory-run must not force push." >&2
    exit 2
  fi
  # Block pushes targeting main.
  if [[ " $args" =~ [[:space:]:](refs/heads/)?main([^[:alnum:]_.-]|$) ]]; then
    echo "BLOCKED: factory-run must not push to main." >&2
    exit 2
  fi
  rest="$after"
done

# Block recursive force deletes.
if [[ "$cmd" =~ $RM_RF_PATTERN ]]; then
  echo "BLOCKED: factory-run must not run rm -rf." >&2
  exit 2
fi

exit 0
