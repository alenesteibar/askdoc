# Sourced by hooks: prints the Bash command from the PreToolUse JSON on stdin.
# Uses jq when present (host), else ruby (Docker web container); fails on invalid JSON.
read_command() {
  if command -v jq >/dev/null 2>&1; then
    jq -r '.tool_input.command // empty'
  else
    ruby -rjson -e 'print JSON.parse($stdin.read).dig("tool_input", "command").to_s'
  fi
}
