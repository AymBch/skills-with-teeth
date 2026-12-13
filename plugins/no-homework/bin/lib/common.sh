#!/usr/bin/env bash

# Common helpers for the no-homework `hw` CLI. Sourced by bin/hw.

# Print usage and exit with status 2.
hw_usage() {
  cat >&2 <<'USAGE'
usage: hw doctor [--host claude|codex|copilot]   check the state dir, PATH and the host's hooks
usage: hw check [--host H] [--session S] [--transcript F]   read a reply on stdin
usage: hw report     the 7- and 30-day Handoff rate, counts and errors
usage: hw fail <message>   record an error for the next report (hooks use it)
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

# Print the daily roll-up path.
hw_daily_path() {
  printf '%s/daily.tsv\n' "$(hw_state_dir)"
}

# Print the errors file path (errors `hw` hit; shown by `hw report`).
hw_errors_path() {
  printf '%s/errors.tsv\n' "$(hw_state_dir)"
}

# Print the file that holds the epoch of the last roll-up.
hw_rollup_stamp_path() {
  printf '%s/rollup.stamp\n' "$(hw_state_dir)"
}

# Print the current time in epoch seconds; HW_NOW overrides it (tests).
hw_now() {
  if [ -n "${HW_NOW:-}" ]; then
    printf '%s\n' "${HW_NOW}"
  else
    date +%s
  fi
}
