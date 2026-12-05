#!/usr/bin/env bash

# Common helpers for the honest-estimates `est` CLI. Sourced by bin/est.

# Print the only supported usage and exit with status 2.
est_usage() {
  printf '%s\n' "usage: est doctor" >&2
  exit 2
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
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/honest-estimates/record.tsv"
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
