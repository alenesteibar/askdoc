#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

if [[ "$cmd" =~ $GH_PATTERN ]] || [[ "$cmd" =~ ${GIT_PREFIX}push([^[:alnum:]_.-]|$) ]]; then
  echo "BLOCKED: implementer cannot run 'git push' or 'gh' commands." >&2
  exit 2
fi

if [[ "$cmd" =~ $RM_RF_PATTERN ]]; then
  echo "BLOCKED: implementer must not run rm -rf." >&2
  exit 2
fi

exit 0
