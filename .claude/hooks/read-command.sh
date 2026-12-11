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
# `rm` with recursive and force flags in any order (-rf, -fr, -Rf, -r -f, --recursive --force).
RM_RF_PATTERN='(^|[^[:alnum:]_.-])rm[[:space:]]+.*(-[a-zA-Z]*[rR][a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*[rR]|--recursive.*--force|--force.*--recursive|-[rR][[:space:]]+-f|-f[[:space:]]+-[rR])'
# `git` followed by optional global flags (e.g. -C . or -c k=v) before the subcommand.
GIT_PREFIX='(^|[^[:alnum:]_.-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+'

# True when $1 (the text after `gh`) is a `gh issue list` call that requests only issue numbers,
# so no titles, bodies or comments reach the orchestrator.
issue_number_list() {
  local stops=$';&|\n`)'
  local call="${1%%[$stops]*}"
  [[ "$call" =~ ^[[:blank:]]*issue[[:blank:]]+list[[:blank:]] ]] &&
    [[ "$call" =~ [[:blank:]]--json[[:blank:]=]+number([[:blank:]]|$) ]] &&
    [[ ! "$call" =~ --json.*--json ]]
}
