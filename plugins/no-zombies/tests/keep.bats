#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="keep-session-$$"
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK"
}

teardown() {
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

wait_gone() {
  local i=0
  while alive "$1" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$1"
}

# Run a long sleep through nz in the background and print its pid once the
# Ledger has it. The pid is recorded for teardown.
start_owned() {
  local f="$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv" i=0 pid
  ("$NZ" run -- sleep 600 >/dev/null 2>&1 3>&- &)
  while [ -z "$(ledger_process_pid "$f" 2>/dev/null)" ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  pid="$(ledger_process_pid "$f")"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

@test "keep requires a reason" {
  local pid
  pid="$(start_owned)"
  run -2 "$NZ" keep "$pid"
  run -2 "$NZ" keep "$pid" ""
  run "$NZ" clean
  [ "$status" -eq 0 ]
  wait_gone "$pid"
}

@test "keep on an unknown id fails" {
  run -1 "$NZ" keep 999999 "why"
}

@test "a Kept entry survives clean and is listed with its reason" {
  local pid
  pid="$(start_owned)"
  run "$NZ" keep "$pid" "dev server for the user"
  [ "$status" -eq 0 ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$pid"
  run "$NZ" report
  [[ "$output" == *"Kept: $pid"*"dev server for the user"* ]]
}

@test "a released entry is Owned again and clean kills it" {
  local pid
  pid="$(start_owned)"
  "$NZ" keep "$pid" "for now"
  run "$NZ" release "$pid"
  [ "$status" -eq 0 ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  wait_gone "$pid"
}

@test "keep on an already Kept entry fails with no Owned entry" {
  local pid
  pid="$(start_owned)"
  "$NZ" keep "$pid" "first"
  run -1 "$NZ" keep "$pid" "second"
  [[ "$output" == *"no Owned entry"* ]]
  run "$NZ" report
  [[ "$output" == *"(reason: first)"* ]]
}

@test "release of an entry that is not Kept fails" {
  local pid
  pid="$(start_owned)"
  run -1 "$NZ" release "$pid"
  alive "$pid"
}
