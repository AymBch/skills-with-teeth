#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="detached-session-$$"
  FIX="$BATS_TEST_DIRNAME/fixtures"
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK"
}

# Kill only what this test created: PIDs recorded in $WORK pid files and
# the tracked fixtures from helpers.bash. Never anything else.
teardown() {
  local f pid
  for f in "$WORK"/*.pid; do
    [ -f "$f" ] || continue
    pid="$(cut -d' ' -f1 "$f")"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -KILL "$pid" 2>/dev/null || true
  done
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

@test "clean removes nohup and double-forked processes; Decoy survives" {
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local noh dmn
  noh="$(cat "$WORK/nohup.pid")"
  dmn="$(cat "$WORK/daemon.pid")"
  alive "$noh"
  alive "$dmn"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  ! alive "$noh"
  ! alive "$dmn"
  alive "$decoy"
}

@test "clean removes a setsid process; Decoy survives" {
  command -v setsid >/dev/null || skip "setsid not available"
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local ssd
  ssd="$(cat "$WORK/setsid.pid")"
  alive "$ssd"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  ! alive "$ssd"
  alive "$decoy"
}

@test "a detached process without the marker is not added and survives clean" {
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK" scrub
  [ "$status" -eq 0 ]
  local scr noh
  scr="$(cat "$WORK/scrubbed.pid")"
  noh="$(cat "$WORK/nohup.pid")"
  alive "$scr"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  ! alive "$noh"
  alive "$scr"
  alive "$decoy"
}
