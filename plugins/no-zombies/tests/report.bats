#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="report-session-$$"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
}

teardown() {
  kill_tracked
}

# Record a tracked sleep in its own group as an Owned process; print its pid.
owned_sleep() {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "sleep 600" "$(date +%s)" Owned
  printf '%s\n' "$pid"
}

@test "quiet report prints nothing when nothing needs attention" {
  run "$NZ" report --quiet
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "quiet report ignores an entry whose process is gone" {
  local pid i=0
  pid="$(owned_sleep)"
  kill -KILL "$pid"
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  run "$NZ" report --quiet
  [ -z "$output" ]
}

@test "quiet report is one line for Owned, Kept and wrap failures together" {
  local a b
  a="$(owned_sleep)"
  b="$(owned_sleep)"
  "$NZ" keep "$b" "long-lived" >/dev/null
  nz_log_wrap_failure "could not record: x"
  run "$NZ" report --quiet
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == *"1 Owned"* ]]
  [[ "$output" == *"1 Kept"* ]]
  [[ "$output" == *"1 wrap failed"* ]]
}

@test "a wrap failure shows in the full report and once per session in quiet" {
  nz_log_wrap_failure "could not record: sleep 5"
  run "$NZ" report
  [[ "$output" == *"Wrap failure: could not record: sleep 5"* ]]
  run "$NZ" report --quiet
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == *"1 wrap failed"* ]]
  run "$NZ" report --quiet
  [ -z "$output" ]
  nz_log_wrap_failure "could not record: sleep 6"
  run "$NZ" report --quiet
  [[ "$output" == *"1 wrap failed"* ]]
}

@test "one session's quiet report leaves the log intact for another session" {
  nz_log_wrap_failure "could not record: sleep 5"
  run "$NZ" report --quiet
  [ "${#lines[@]}" -eq 1 ]
  NZ_SESSION="other-session-$$" run "$NZ" report --quiet
  [[ "$output" == *"1 wrap failed"* ]]
  run "$NZ" report
  [[ "$output" == *"Wrap failure: could not record: sleep 5"* ]]
}

@test "full report lists Owned and Kept with reason" {
  local a b
  a="$(owned_sleep)"
  b="$(owned_sleep)"
  "$NZ" keep "$b" "try in browser" >/dev/null
  run "$NZ" report
  [[ "$output" == *"Owned: $a sleep 600"* ]]
  [[ "$output" == *"Kept: $b sleep 600 (reason: try in browser)"* ]]
}

@test "full report says so when nothing is running" {
  run "$NZ" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nothing Owned or Kept"* ]]
}

@test "report with no session lists every session's Owned entries" {
  local mine other
  mine="$(owned_sleep)"
  other="$(NZ_SESSION="other-session-$$"; owned_sleep)"
  NZ_SESSION="" run --separate-stderr "$NZ" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Owned: $mine sleep 600"* ]] || false
  [[ "$output" == *"Owned: $other sleep 600"* ]] || false
  [[ "$stderr" != *"NZ_SESSION"* ]] || false
}

@test "report with no session and no Ledger says nothing is running" {
  NZ_SESSION="" run --separate-stderr "$NZ" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nothing Owned or Kept is running"* ]] || false
}

@test "quiet report still needs a session" {
  NZ_SESSION="" run "$NZ" report --quiet
  [ "$status" -ne 0 ]
}

@test "full report lists an Owned entry whose Ledger command field is empty" {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "" "$(date +%s)" Owned
  run "$NZ" report
  [[ "$output" == *"Owned: $pid"* ]]
}

@test "keep and release work on an entry whose Ledger command field is empty" {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "" "$(date +%s)" Owned
  run "$NZ" keep "$pid" "try in browser"
  [ "$status" -eq 0 ]
  run "$NZ" report
  [[ "$output" == *"Kept: $pid"*"(reason: try in browser)"* ]]
  run "$NZ" release "$pid"
  [ "$status" -eq 0 ]
  run "$NZ" report
  [[ "$output" == *"Owned: $pid"* ]]
}
