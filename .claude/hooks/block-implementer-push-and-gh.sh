#!/usr/bin/env bash
set -euo pipefail

# Fail closed if input cannot be parsed.
cmd=$(jq -r '.tool_input.command // empty') || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

if [[ "$cmd" == *"git push"* ]] || [[ "$cmd" =~ (^|[;&|])[[:space:]]*gh[[:space:]] ]]; then
  echo "BLOCKED: implementer cannot run 'git push' or 'gh' commands." >&2
  exit 2
fi

exit 0
