#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; (( rc == 0 )) || exit 2' EXIT

source "$(dirname "$0")/read-command.sh"

# Fail closed if input cannot be parsed.
cmd=$(read_command 2>/dev/null) || {
  echo "BLOCKED: failed to parse hook input." >&2
  exit 2
}

# True when the text after `gh` starts an allowed call.
allowed_gh_call() {
  [[ "$1" =~ ^[[:blank:]]*(issue[[:blank:]]+view|pr[[:blank:]]+create)([^[:alnum:]_.-]|$) ]] || issue_number_list "$1"
}

# Allow only `gh issue view`, `gh issue list --json number`, and `gh pr create`; block every other `gh` command.
rest="$cmd"
while [[ "$rest" =~ $GH_PATTERN ]]; do
  delim="${BASH_REMATCH[2]}"
  after="${rest#*"${BASH_REMATCH[0]}"}"
  if [[ "$delim" != [[:blank:]] ]] || ! allowed_gh_call "$after"; then
    echo "BLOCKED: factory-run only allows 'gh issue view', 'gh issue list --json number', and 'gh pr create'." >&2
    exit 2
  fi
  rest="$after"
done

# Prints the current command's arguments up to the first unquoted command separator
# (`;`, `|`, newline, unmatched `)`, or `&` not part of `>&`/`&>`), respecting quotes,
# backslash escapes (including line continuations), and nested `$(...)`.
extract_command_args() {
  local s="$1" len=${#1} i=0 ch next prev="" in_single=0 in_double=0 depth=0 out=""
  while (( i < len )); do
    ch="${s:i:1}"
    next="${s:i+1:1}"
    if (( in_single )); then
      if [[ "$ch" == "'" ]]; then
        in_single=0
      fi
      out+="$ch"
    elif (( in_double )); then
      if [[ "$ch" == "\\" && -n "$next" ]]; then
        out+="$ch$next"
        i=$(( i + 2 ))
        prev="$next"
        continue
      fi
      if [[ "$ch" == '"' ]]; then
        in_double=0
      fi
      out+="$ch"
    else
      if [[ "$ch" == "\\" && -n "$next" ]]; then
        if [[ "$next" == $'\n' ]]; then
          out+=" "
        else
          out+="$ch$next"
        fi
        i=$(( i + 2 ))
        prev="$next"
        continue
      fi
      case "$ch" in
        "'")
          in_single=1
          out+="$ch"
          ;;
        '"')
          in_double=1
          out+="$ch"
          ;;
        '$')
          if [[ "$next" == "(" ]]; then
            depth=$(( depth + 1 ))
            out+='$('
            i=$(( i + 2 ))
            prev="("
            continue
          fi
          out+="$ch"
          ;;
        ')')
          if (( depth > 0 )); then
            depth=$(( depth - 1 ))
            out+="$ch"
          else
            break
          fi
          ;;
        ';'|'|'|$'\n')
          if (( depth == 0 )); then
            break
          fi
          out+="$ch"
          ;;
        '&')
          if (( depth == 0 )) && [[ "$prev" != ">" && "$next" != ">" ]]; then
            break
          fi
          out+="$ch"
          ;;
        *)
          out+="$ch"
          ;;
      esac
    fi
    prev="$ch"
    i=$(( i + 1 ))
  done
  printf '%s' "$out"
}

# Check each `git push` command up to the next command separator so later commands
# (e.g. `&& gh pr create --base main`) do not trigger push rules.
rest="$cmd"
while [[ "$rest" =~ ${GIT_PREFIX}push([[:space:]]|$) ]]; do
  after="${rest#*"${BASH_REMATCH[0]}"}"
  args="$(extract_command_args "$after")"
  unquoted="${args//[\"\']/}"
  # Block force pushes (flags, combined short flags like -fu, or +refspec).
  if [[ " $unquoted" =~ [[:space:]]((--force|--force-with-lease|--force-if-includes|-[[:alpha:]]*f[[:alpha:]]*)([^[:alnum:]_.-]|$)|\+) ]]; then
    echo "BLOCKED: factory-run must not force push." >&2
    exit 2
  fi
  # Block pushes targeting main.
  if [[ " $unquoted" =~ [[:space:]:](refs/heads/)?main([^[:alnum:]_.-]|$) ]]; then
    echo "BLOCKED: factory-run must not push to main." >&2
    exit 2
  fi
  rest="$after"
done

# Block recursive force deletes.
if [[ "$cmd" =~ $RM_RF_PATTERN ]]; then
  echo "BLOCKED: factory-run must not run rm -rf." >&2
  exit 2
fi

exit 0
