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
    # The PID may have been reused: only kill what is still our sleep.
    case "$(ps -o command= -p "$pid" 2>/dev/null)" in
      sleep*) kill -KILL "$pid" 2>/dev/null || true ;;
    esac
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

@test "an unreadable environment means the process is not added" {
  local decoy shim empty realps
  decoy="$(start_decoy)"
  shim="$BATS_TEST_TMPDIR/shim"
  empty="$BATS_TEST_TMPDIR/emptyproc"
  mkdir -p "$shim" "$empty"
  realps="$(command -v ps)"
  cat > "$shim/ps" <<SHIM
#!/bin/sh
for a in "\$@"; do
  [ "\$a" = "-E" ] && exit 0
done
exec "$realps" "\$@"
SHIM
  chmod +x "$shim/ps"

  PATH="$shim:$PATH" NZ_PROC_DIR="$empty" run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local noh
  noh="$(cat "$WORK/nohup.pid")"
  alive "$noh"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  alive "$noh"
  alive "$decoy"
}

@test "clean removes detached processes after an interrupted command" {
  "$NZ" run -- bash -c "bash '$FIX/detached.sh' '$WORK'; sleep 600" >/dev/null 2>&1 3>&- &
  local nzpid=$!
  local i=0
  while [ ! -s "$WORK/daemon.pid" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  [ -s "$WORK/daemon.pid" ]
  sleep 0.5
  kill -TERM "$nzpid"
  wait "$nzpid" || true

  local noh dmn
  noh="$(cat "$WORK/nohup.pid")"
  dmn="$(cat "$WORK/daemon.pid")"
  alive "$noh"
  alive "$dmn"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  ! alive "$noh"
  ! alive "$dmn"
}
