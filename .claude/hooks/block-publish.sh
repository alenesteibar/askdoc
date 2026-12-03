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

# Allow only `gh issue view`; block every other `gh` command.
rest="$cmd"
while [[ "$rest" =~ $GH_PATTERN ]]; do
  delim="${BASH_REMATCH[2]}"
  after="${rest#*"${BASH_REMATCH[0]}"}"
  if [[ "$delim" != [[:blank:]] ]] || [[ ! "$after" =~ ^[[:blank:]]*issue[[:blank:]]+view([^[:alnum:]_.-]|$) ]]; then
    echo "BLOCKED: factory test skills only allow 'gh issue view'." >&2
    exit 2
  fi
  rest="$after"
done

exit 0
