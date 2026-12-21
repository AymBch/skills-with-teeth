#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="clean-session-$$"
  # The hook wrapper exports this in an agent's shell; the tests that check a
  # refused Ledger need the strict default, so never inherit it.
  unset NZ_FAIL_OPEN
  FIX="$BATS_TEST_DIRNAME/fixtures"
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  # Canary in the suite's own process group: a signal sent to group 0 or to
  # the suite's group would kill it.
  sleep 600 >/dev/null 2>&1 3>&- &
  CANARY=$!
  echo "$CANARY" > "$WORK/canary.canary"
}

# Kill only what this test created: PIDs recorded in $WORK pid files and
# the tracked fixtures from helpers.bash. Never anything else.
teardown() {
  local f pid
  # The canary must have survived the whole test.
  local canary_alive=0
  kill -0 "$CANARY" 2>/dev/null && canary_alive=1
  safe_pid "$CANARY" && kill "$CANARY" 2>/dev/null
  [ "$canary_alive" -eq 1 ]
  for f in "$WORK"/*.pid "$WORK"/server.info; do
    [ -f "$f" ] || continue
    pid="$(cut -d' ' -f1 "$f")"
    safe_pid "$pid" || continue
    kill -KILL "$pid" 2>/dev/null || true
  done
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

# Start a Decoy in its own process group, outside nz. Prints its PID.
start_group_decoy() {
  ( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )
}

needs_python() {
  command -v python3 >/dev/null || skip "python3 needed for the dev server fixture"
}

ledger_file() {
  printf '%s\n' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
}

# Wait (max 5 s) until the session Ledger has a line.
wait_for_ledger() {
  local i=0
  while [ -z "$(ledger_process_pid "$(ledger_file)" 2>/dev/null)" ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  [ -n "$(ledger_process_pid "$(ledger_file)")" ]
}

@test "run passes through exit code and output" {
  run -7 "$NZ" run -- bash -c 'echo out; echo err >&2; exit 7'
  [[ "$output" == *"out"* ]]
  [[ "$output" == *"err"* ]]
}

@test "run records a Ledger line: process, pid, start time, pgid, command, time, Owned" {
  run "$NZ" run -- bash -c 'sleep 0.3'
  [ "$status" -eq 0 ]
  local line
  line="$(nz_ledger_read | awk -F'\t' '$1 == "process"')"
  [ "$(printf '%s\n' "$line" | wc -l | tr -d ' ')" = "1" ]
  local kind pid start pgid cmd time state
  IFS=$'\t' read -r kind pid start pgid cmd time state <<< "$line"
  [ "$kind" = "process" ]
  [[ "$pid" =~ ^[0-9]+$ ]]
  [ -n "$start" ]
  [ "$pgid" = "$pid" ]
  [[ "$(nz_ledger_unescape "$cmd")" == *"sleep 0.3"* ]]
  [[ "$time" =~ ^[0-9]+$ ]]
  [ "$state" = "Owned" ]
}

@test "run keeps tabs and newlines of the command intact in the Ledger" {
  run "$NZ" run -- bash -c $'true\t\n# tab and newline'
  [ "$status" -eq 0 ]
  local line cmd
  line="$(nz_ledger_read | awk -F'\t' '$1 == "process"')"
  [ "$(printf '%s\n' "$line" | wc -l | tr -d ' ')" = "1" ]
  IFS=$'\t' read -r _ _ _ _ cmd _ <<< "$line"
  [[ "$(nz_ledger_unescape "$cmd")" == *$'true\t\n# tab and newline'* ]]
}

@test "run creates the Ledger dir 0700" {
  run "$NZ" run -- true
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' "$XDG_STATE_HOME/no-zombies" 2>/dev/null || stat -f '%Lp' "$XDG_STATE_HOME/no-zombies")" = "700" ]
}

@test "run puts the command in its own process group" {
  "$NZ" run -- sleep 600 >/dev/null 2>&1 3>&- &
  wait_for_ledger
  local pid
  pid="$(ledger_process_pid "$(ledger_file)")"
  echo "$pid" > "$WORK/run.pid"
  [ "$(ps -o pgid= -p "$pid" | tr -d ' ')" = "$pid" ]
  [ "$(ps -o pgid= -p "$pid" | tr -d ' ')" != "$(ps -o pgid= -p $$ | tr -d ' ')" ]
}

@test "clean removes dev server, sleep 1800 and background child; Decoy survives" {
  needs_python
  local decoy
  decoy="$(start_group_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"

  run "$NZ" run -- bash "$FIX/leak.sh" "$WORK"
  [ "$status" -eq 0 ]
  local srv port slp chd
  srv="$(cut -d' ' -f1 "$WORK/server.info")"
  port="$(cut -d' ' -f2 "$WORK/server.info")"
  slp="$(cat "$WORK/sleep.pid")"
  chd="$(cat "$WORK/child.pid")"
  alive "$srv"
  alive "$slp"
  alive "$chd"
  (exec 9<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null

  run "$NZ" clean
  [ "$status" -eq 0 ]

  ! alive "$srv"
  ! alive "$slp"
  ! alive "$chd"
  ! (exec 9<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null
  alive "$decoy"
}

@test "clean escalates to SIGKILL after 5 s for a process that ignores SIGTERM" {
  "$NZ" run -- bash -c 'trap "" TERM; while :; do sleep 1; done' >/dev/null 2>&1 3>&- &
  wait_for_ledger
  local pid
  pid="$(ledger_process_pid "$(ledger_file)")"
  echo "$pid" > "$WORK/stubborn.pid"
  alive "$pid"

  local t0 t1
  t0="$(date +%s)"
  run "$NZ" clean
  t1="$(date +%s)"
  [ "$status" -eq 0 ]
  ! alive "$pid"
  [ $((t1 - t0)) -ge 4 ]
}

@test "a reused PID (different start time) is dropped, never killed" {
  local decoy
  decoy="$(start_group_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"
  nz_ledger_append process "$decoy" "Mon Jan  1 00:00:00 2001" "$decoy" "old command" 1000000000 Owned

  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$decoy"
  # The stale entry is gone from the Ledger.
  [ -z "$(nz_ledger_read)" ]
}

@test "clean refuses a Ledger dir writable by others and kills nothing" {
  local decoy start
  decoy="$(start_group_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"
  start="$(LC_ALL=C ps -o lstart= -p "$decoy" | awk '{$1=$1; print}')"
  nz_ledger_append process "$decoy" "$start" "$decoy" "forged" 1000000000 Owned
  chmod 0777 "$XDG_STATE_HOME/no-zombies"

  run "$NZ" clean
  [ "$status" -ne 0 ]
  alive "$decoy"
}

@test "run refuses a Ledger dir writable by others and does not run the command" {
  mkdir -p "$XDG_STATE_HOME/no-zombies"
  chmod 0777 "$XDG_STATE_HOME/no-zombies"
  run "$NZ" run -- touch "$WORK/ran"
  [ "$status" -ne 0 ]
  [ ! -e "$WORK/ran" ]
}

@test "clean with no Ledger succeeds and kills nothing" {
  local decoy
  decoy="$(start_group_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"
  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$decoy"
}

@test "a tmpdir line first in the Ledger carries no pid and signals nothing; the canary lives" {
  "$NZ" run -- true
  local first
  first="$(head -n 1 "$(ledger_file)")"
  [ "$(printf '%s' "$first" | cut -f1)" = "tmpdir" ]
  [ "$(printf '%s' "$first" | cut -f2)" = "-" ]
  [ "$(printf '%s' "$first" | cut -f4)" = "-" ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$CANARY"
}

@test "clean never signals a legacy tmpdir line with pid and group 0" {
  nz_ledger_append tmpdir 0 - 0 "$WORK/gone" "$(date +%s)" Owned
  nz_ledger_append process 0 1 0 "bogus" "$(date +%s)" Owned
  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$CANARY"
}

@test "clean kills an Owned process whose Ledger command field is empty" {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  echo "$pid" > "$WORK/empty-cmd.pid"
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "" "$(date +%s)" Owned
  run "$NZ" clean
  [ "$status" -eq 0 ]
  local i=0
  while alive "$pid" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$pid"
}

@test "clean kills an Owned process whose command holds a raw \\037" {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  echo "$pid" > "$WORK/unit-sep.pid"
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" $'sleep\037600' "$(date +%s)" Owned
  run "$NZ" clean
  [ "$status" -eq 0 ]
  local i=0
  while alive "$pid" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$pid"
}
