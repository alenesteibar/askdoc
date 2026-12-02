#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# Allow only `gh issue view` and `gh pr create`; block every other `gh` command.
rest="$cmd"
while [[ "$rest" =~ $GH_PATTERN ]]; do
  delim="${BASH_REMATCH[2]}"
  after="${rest#*"${BASH_REMATCH[0]}"}"
  if [[ "$delim" != [[:blank:]] ]] || [[ ! "$after" =~ ^[[:blank:]]*(issue[[:blank:]]+view|pr[[:blank:]]+create)([^[:alnum:]_.-]|$) ]]; then
    echo "BLOCKED: factory-run only allows 'gh issue view' and 'gh pr create'." >&2
    exit 2
  fi
  rest="$after"
done

# Block force pushes (flags, combined short flags like -fu, or +refspec).
if [[ "$cmd" =~ ${GIT_PREFIX}push[[:space:]](.*[[:space:]])?((--force|--force-with-lease|--force-if-includes|-[[:alpha:]]*f[[:alpha:]]*)([^[:alnum:]_.-]|$)|\+) ]]; then
  echo "BLOCKED: factory-run must not force push." >&2
  exit 2
fi

# Block pushes targeting main.
if [[ "$cmd" =~ ${GIT_PREFIX}push[[:space:]](.*[[:space:]:])?(refs/heads/)?main([^[:alnum:]_.-]|$) ]]; then
  echo "BLOCKED: factory-run must not push to main." >&2
  exit 2
fi

# Block recursive force deletes.
if [[ "$cmd" =~ (^|[^[:alnum:]_.-])rm[[:space:]]+.*(-[a-zA-Z]*[rR][a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*[rR]|--recursive.*--force|--force.*--recursive|-[rR][[:space:]]+-f|-f[[:space:]]+-[rR]) ]]; then
  echo "BLOCKED: factory-run must not run rm -rf." >&2
  exit 2
fi

exit 0
