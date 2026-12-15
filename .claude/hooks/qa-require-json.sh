#!/usr/bin/env bash
# PreToolUse hook for the qa agent's SubagentHandback: blocks a report that does not end with
# the ```json block the orchestrator validates, so the agent rewrites it instead of stopping the run.
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

FORMAT_HINT='End the report with exactly one ```json block and nothing after it: {"result": "PASS" or "FAIL", "checks": [{"id": "C1", "name": "...", "passed": true, "expected": "...", "actual": "..."}]}. Send the hand-back again with the full report plus that block.'

block() {
  echo "BLOCKED: $1 $FORMAT_HINT" >&2
  exit 2
}

# Prints the body of the last ```json block when nothing but whitespace follows its closing fence.
last_json_block() {
  awk '
    /^[[:space:]]*```json[[:space:]]*$/ { inside = 1; body = ""; closed = 0; next }
    inside && /^[[:space:]]*```[[:space:]]*$/ { inside = 0; closed = 1; next }
    inside { body = body $0 "\n"; next }
    closed && NF { closed = 0; body = "" }
    END { if (closed) printf "%s", body; else exit 1 }
  '
}

message=$(jq -r '.tool_input.message // empty' 2>/dev/null) || block "failed to parse hook input."
[[ -n "$message" ]] || block "the report is empty."

json=$(printf '%s\n' "$message" | last_json_block) || block "the report does not end with a \`\`\`json block."

printf '%s' "$json" | jq -e '
  (.result == "PASS" or .result == "FAIL") and
  (.checks | type == "array" and length > 0)
' >/dev/null 2>&1 || block "the final \`\`\`json block is not valid JSON with a \"result\" and a non-empty \"checks\" list."

exit 0
