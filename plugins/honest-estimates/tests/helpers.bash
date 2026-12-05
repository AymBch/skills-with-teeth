#!/usr/bin/env bash

# Shared helpers for the honest-estimates bats tests. Sourced via `load helpers`.
#
# Every test runs against a fresh per-test state dir (so tests never touch the
# real Track record) and a fixed fake clock (EST_NOW), set up by
# setup_state_dir in the test's setup().

# Absolute path to the est CLI under test, resolved from this helper's location.
EST="$(cd "$(dirname "${BASH_SOURCE[0]}")/../bin" && pwd)/est"
export EST

# The per-test XDG_STATE_HOME, created by setup_state_dir and removed by
# teardown_state_dir.
EST_TEST_STATE_DIR=""

# Create a fresh state dir, point XDG_STATE_HOME at it, and fix the clock
# unless the test has already chosen one.
setup_state_dir() {
  EST_TEST_STATE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/est-test-state-XXXXXX")"
  export XDG_STATE_HOME="$EST_TEST_STATE_DIR"
  export EST_NOW="${EST_NOW:-1000000000}"
}

# Remove the state dir if it is still set and present, then forget it.
teardown_state_dir() {
  if [[ -n "$EST_TEST_STATE_DIR" && -d "$EST_TEST_STATE_DIR" ]]; then
    rm -rf "$EST_TEST_STATE_DIR"
  fi
  EST_TEST_STATE_DIR=""
}
