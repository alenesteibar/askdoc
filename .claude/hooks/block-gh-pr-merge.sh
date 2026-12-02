#!/usr/bin/env bash
set -euo pipefail

# Fail closed if input cannot be parsed.
cmd=$(jq -r '.tool_input.command // empty') || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

if [[ "$cmd" == *"gh pr merge"* ]]; then
  echo "BLOCKED: factory-run must never merge a PR." >&2
  exit 2
fi

exit 0
