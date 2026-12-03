#!/usr/bin/env bash

# Shared helpers for the no-zombies bats tests. Sourced via `load helpers`.
#
# PIDs started by tests are recorded in a file under $TMPDIR keyed by the
# shell PID, so the record survives subshells and command substitution (bash
# keeps $$ unchanged inside subshells). kill_tracked only ever kills the PIDs
# recorded in that file.

# Absolute path to the nz CLI under test, resolved from this helper's location.
NZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../bin" && pwd)/nz"
export NZ

# File recording the PIDs of processes the tests started.
NZ_TEST_PID_FILE="${TMPDIR:-/tmp}/nz-test-pids-$$"

# Start a test-owned background process, record its PID and print the PID.
start_fixture() {
  local pid
  "$@" >/dev/null 2>&1 &
  pid=$!
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

# Start a Decoy: a long-lived process started directly, as if by the user.
start_decoy() {
  start_fixture sleep 600
}

# Succeed only for a PID that is a plain number above 1: never 0, 1 or empty.
safe_pid() {
  [[ "${1:-}" =~ ^[0-9]+$ ]] && (( $1 > 1 ))
}

# Print the PID of the last `process` line of a Ledger file (by kind, never by
# position).
ledger_process_pid() {
  awk -F'\t' '$1 == "process" { p = $2 } END { if (p != "") print p }' "$1"
}

# Kill every recorded PID that is still alive, then clear the record.
kill_tracked() {
  if [[ -f "$NZ_TEST_PID_FILE" ]]; then
    local pid
    while IFS= read -r pid; do
      if safe_pid "$pid" && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
      fi
    done < "$NZ_TEST_PID_FILE"
    rm -f "$NZ_TEST_PID_FILE"
  fi
}

# Succeed on a macOS host where `ps -E` cannot read the environment of Apple
# binaries such as /bin/sleep (ADR 0010). Hosts with System Integrity
# Protection off (some CI runners) can read it.
apple_env_unreadable() {
  [[ "$(uname -s)" == "Darwin" ]] || return 1
  local pid out
  NZ_PROBE_VAR=nz-probe sleep 20 >/dev/null 2>&1 3>&- &
  pid=$!
  sleep 0.5
  out="$(LC_ALL=C ps -E -ww -o command= -p "$pid" 2>/dev/null)"
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  [[ "$out" != *NZ_PROBE_VAR=nz-probe* ]]
}

# Skip a test that relies on Apple binaries' environment being unreadable.
need_apple_unreadable() {
  apple_env_unreadable || skip "this host can read Apple binaries' environment (or is not macOS)"
}
