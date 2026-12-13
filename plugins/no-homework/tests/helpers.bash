#!/usr/bin/env bash

# Shared helpers for the no-homework bats tests. Sourced via `load helpers`.
#
# Every test runs against a fresh per-test state dir (so tests never touch the
# real Handoff log) and a fixed fake clock (HW_NOW, epoch seconds), set up by
# setup_state_dir in the test's setup().

# Absolute path to the hw CLI under test, resolved from this helper's location.
HW="$(cd "$(dirname "${BASH_SOURCE[0]}")/../bin" && pwd)/hw"
export HW

# The per-test XDG_STATE_HOME, created by setup_state_dir and removed by
# teardown_state_dir.
HW_TEST_STATE_DIR=""

# Create a fresh state dir, point XDG_STATE_HOME at it, and fix the clock
# unless the test has already chosen one.
setup_state_dir() {
  HW_TEST_STATE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hw-test-state-XXXXXX")"
  export XDG_STATE_HOME="$HW_TEST_STATE_DIR"
  export HW_NOW="${HW_NOW:-1000000000}"
}

# Remove the state dir if it is still set and present, then forget it.
teardown_state_dir() {
  if [[ -n "$HW_TEST_STATE_DIR" && -d "$HW_TEST_STATE_DIR" ]]; then
    chmod -R u+rwx "$HW_TEST_STATE_DIR"
    rm -rf "$HW_TEST_STATE_DIR"
  fi
  HW_TEST_STATE_DIR=""
}
