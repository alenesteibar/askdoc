#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# `gh` anywhere it can start a command: new line, $(...), backticks, env gh, /usr/bin/gh.
GH_PATTERN='(^|[^[:alnum:]_.-])gh([[:space:]]|$)'
# `git` followed by optional global flags (e.g. -C . or -c k=v) before the subcommand.
GIT_PREFIX='(^|[^[:alnum:]_.-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+'
GIT_WRITE_SUBCOMMANDS='(push|commit|checkout|switch|reset|stash|restore|clean|rebase|merge|cherry-pick|revert|apply|am|add|rm|mv)([[:space:]]|$)'

if [[ "$cmd" =~ $GH_PATTERN ]] || [[ "$cmd" =~ ${GIT_PREFIX}push([[:space:]]|$) ]]; then
  echo "BLOCKED: qa agent cannot run 'git push' or 'gh' commands." >&2
  exit 2
fi

if [[ "$cmd" =~ ${GIT_PREFIX}${GIT_WRITE_SUBCOMMANDS} ]]; then
  echo "BLOCKED: qa agent is read-only and cannot change the git working tree or history." >&2
  exit 2
fi

shopt -s nocasematch
if [[ "$cmd" == *"askdoc.alenesteibar.com"* ]] || [[ "$cmd" == *"fly.dev"* ]]; then
  echo "BLOCKED: qa agent must only target localhost, never production or fly.dev." >&2
  exit 2
fi

exit 0
