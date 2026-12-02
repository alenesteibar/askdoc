# Sourced by hooks: prints the Bash command (or tool URL) from PreToolUse JSON on stdin.
# Uses jq when present (host), else ruby (Docker web container); fails on invalid JSON.
read_command() {
  if command -v jq >/dev/null 2>&1; then
    jq -r '.tool_input.command // .tool_input.url // empty'
  else
    ruby -rjson -e 'input = JSON.parse($stdin.read)["tool_input"] || {}; print((input["command"] || input["url"]).to_s)'
  fi
}
