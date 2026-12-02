#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# Block PR merges.
if [[ "$cmd" == *"gh pr merge"* ]]; then
  echo "BLOCKED: factory-run must never merge a PR." >&2
  exit 2
fi

# Block force pushes (flags or +refspec).
if [[ "$cmd" =~ git[[:space:]]+push.*([[:space:]](--force|--force-with-lease|--force-if-includes|-f)([[:space:]=]|$)|[[:space:]]\+) ]]; then
  echo "BLOCKED: factory-run must not force push." >&2
  exit 2
fi

# Block pushes targeting main.
if [[ "$cmd" =~ git[[:space:]]+push.*[[:space:]:]main([[:space:];&|]|$) ]]; then
  echo "BLOCKED: factory-run must not push to main." >&2
  exit 2
fi

# Block recursive force deletes.
if [[ "$cmd" =~ (^|[;&|])[[:space:]]*rm[[:space:]]+.*(-[a-zA-Z]*[rR][a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*[rR]|--recursive.*--force|--force.*--recursive|-[rR][[:space:]]+-f|-f[[:space:]]+-[rR]) ]]; then
  echo "BLOCKED: factory-run must not run rm -rf." >&2
  exit 2
fi

exit 0
