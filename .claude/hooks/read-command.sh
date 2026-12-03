# Sourced by hooks: prints the Bash command (or tool URL) from PreToolUse JSON on stdin,
# and defines shared command-matching patterns.
# Uses jq when present (host), else ruby (Docker web container); fails on invalid JSON.
read_command() {
  if command -v jq >/dev/null 2>&1; then
    jq -r '.tool_input.command // .tool_input.url // empty'
  else
    ruby -rjson -e 'input = JSON.parse($stdin.read)["tool_input"] || {}; print((input["command"] || input["url"]).to_s)'
  fi
}

# `gh` anywhere it can start a command: new line, $(...), backticks, env gh, /usr/bin/gh.
GH_PATTERN='(^|[^[:alnum:]_.-])gh([^[:alnum:]_.-]|$)'
# `git` followed by optional global flags (e.g. -C . or -c k=v) before the subcommand.
GIT_PREFIX='(^|[^[:alnum:]_.-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+'
