#!/usr/bin/env bash

# Common helpers for the honest-estimates `est` CLI. Sourced by bin/est.

# Print usage and exit with status 2.
est_usage() {
  cat >&2 <<'USAGE'
usage: est plan                              read tasks (name TAB tag TAB size|range [TAB source]) on stdin
       est start <task>                      mark the active Agent task in this project
       est done <task>                       close it; hooks measured its Agent time
       est log <task> <duration> [--source <text>]   real time of a Human or Wait task
       est check                             read a reply on stdin; exit 1 if it breaks the estimate rule
       est tick work|idle|end --session <id> called by hooks only
       est fail <text>                       called by hooks only: log a failure that was let through
       est report [--quiet]
       est doctor
USAGE
  exit 2
}

# Print a message to stderr and exit 1.
est_die() {
  printf 'est: %s\n' "$1" >&2
  exit 1
}

# Print the honest-estimates state dir under the user's XDG state dir.
est_state_dir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/honest-estimates"
}

# Print the current project: EST_PROJECT, else the git top-level or the
# working dir's base name. Tabs and newlines are never part of it.
est_project() {
  local p="${EST_PROJECT:-}"
  if [ -z "$p" ]; then
    p="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
    p="${p##*/}"
  fi
  printf '%s\n' "$p" | tr '\t\n' '  ' | sed 's/ *$//'
}

# Print the resolved path of a tool, or the literal word "absent".
est_tool_path() {
  local tool="$1"
  local path
  if path="$(command -v "$tool")"; then
    printf '%s\n' "$path"
  else
    printf '%s\n' "absent"
  fi
}

# Print the Track record file path under the user's XDG state dir.
est_record_path() {
  printf '%s\n' "$(est_state_dir)/record.tsv"
}

# Print the current epoch seconds, or the value of EST_NOW when it is set.
est_now() {
  if [ -n "${EST_NOW:-}" ]; then
    printf '%s\n' "${EST_NOW}"
  else
    date +%s
  fi
}

# Print the doctor report: bash version, tool paths, Track record path, now.
est_doctor() {
  printf 'bash: %s\n' "${BASH_VERSION:-}"
  printf 'awk: %s\n' "$(est_tool_path awk)"
  printf 'date: %s\n' "$(est_tool_path date)"
  printf 'track record: %s\n' "$(est_record_path)"
  printf 'now: %s\n' "$(est_now)"
}
