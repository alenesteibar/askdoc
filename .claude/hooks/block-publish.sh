#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# Block every git push.
if [[ "$cmd" =~ ${GIT_PREFIX}push([^[:alnum:]_.-]|$) ]]; then
  echo "BLOCKED: factory test skills must not push." >&2
  exit 2
fi

# True when the text after `gh` starts an allowed call.
allowed_gh_call() {
  [[ "$1" =~ ^[[:blank:]]*issue[[:blank:]]+view([^[:alnum:]_.-]|$) ]] || issue_number_list "$1"
}

# Allow only `gh issue view` and `gh issue list --json number`; block every other `gh` command.
rest="$cmd"
while [[ "$rest" =~ $GH_PATTERN ]]; do
  delim="${BASH_REMATCH[2]}"
  after="${rest#*"${BASH_REMATCH[0]}"}"
  if [[ "$delim" != [[:blank:]] ]] || ! allowed_gh_call "$after"; then
    echo "BLOCKED: factory test skills only allow 'gh issue view' and 'gh issue list --json number'." >&2
    exit 2
  fi
  rest="$after"
done

exit 0
