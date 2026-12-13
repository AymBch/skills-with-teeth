#!/usr/bin/env bash

# Common helpers for the no-homework `hw` CLI. Sourced by bin/hw.

# Print usage and exit with status 2.
hw_usage() {
  cat >&2 <<'USAGE'
usage: hw doctor     check the state dir and whether another hw is first on PATH
usage: hw check [--host H] [--session S] [--transcript F]   read a reply on stdin
USAGE
  exit 2
}

# Print the no-homework state dir under the user's XDG state dir.
hw_state_dir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/no-homework"
}

# Print the Handoff log path.
hw_log_path() {
  printf '%s/handoffs.tsv\n' "$(hw_state_dir)"
}

# Print the current time in epoch seconds; HW_NOW overrides it (tests).
hw_now() {
  if [ -n "${HW_NOW:-}" ]; then
    printf '%s\n' "${HW_NOW}"
  else
    date +%s
  fi
}
