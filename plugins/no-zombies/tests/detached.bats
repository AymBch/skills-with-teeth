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
    case "$pid" in '' | *[!0-9]*) continue ;; esac
    # The PID may have been reused: only kill what is still our long-running
    # process (a sleep, or the interpreter copied under this test's tmp dir).
    case "$(ps -o command= -p "$pid" 2>/dev/null)" in
      sleep* | "$BATS_TEST_TMPDIR"/longbin/*) kill -KILL "$pid" 2>/dev/null || true ;;
    esac
  done
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

# Bats does not fail a test on a negated command (`! alive x`) unless it is the
# last line of the test, so a bare `! alive` asserts nothing. Use this instead.
not_alive() {
  if alive "$1"; then
    echo "pid $1 is still alive" >&2
    return 1
  fi
}

# Succeed if this session's Ledger has a line for <pid>: the proof that a
# detached process was recorded as Owned, whatever clean does afterwards.
in_ledger() {
  local f="$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  [ -f "$f" ] || return 1
  awk -F'\t' -v p="$1" '$2 == p { f = 1 } END { exit !f }' "$f"
}

# Succeed if a process started with a variable in its environment can be read
# back with `ps -E` (macOS). Arguments: binary, kind (node or python).
marker_readable() {
  local bin="$1" kind="$2" pid out rc=1
  case "$kind" in
    node) NZ_PROBE_VAR=nz-probe "$bin" -e 'setTimeout(function(){},20000)' >/dev/null 2>&1 3>&- & ;;
    python) NZ_PROBE_VAR=nz-probe "$bin" -c 'import time; time.sleep(20)' >/dev/null 2>&1 3>&- & ;;
  esac
  pid=$!
  sleep 0.5
  out="$(LC_ALL=C ps -E -ww -o command= -p "$pid" 2>/dev/null)"
  case "$out" in *NZ_PROBE_VAR=nz-probe*) rc=0 ;; esac
  kill "$pid" 2>/dev/null || true
  return "$rc"
}

# Pick the long-running binary for the detached processes (ADR 0010).
# Linux reads /proc/<pid>/environ, so plain sleep works; so does a macOS host
# that can read Apple binaries (SIP off). Otherwise macOS cannot read the
# environment of Apple binaries (sleep, bash), so copy a non-Apple interpreter
# into the test's tmp dir and use it. Sets MARKER_READABLE to 1 or 0.
choose_long_bin() {
  MARKER_READABLE=0
  unset NZ_LONG_BIN NZ_LONG_KIND
  if [ "$(uname -s)" != "Darwin" ] || ! apple_env_unreadable; then
    MARKER_READABLE=1
    return 0
  fi
  local cand kind src dir="$BATS_TEST_TMPDIR/longbin"
  local dst="$BATS_TEST_TMPDIR/longbin/interp"
  for cand in node:node python3:python python3.13:python python3.12:python; do
    kind="${cand#*:}"
    src="$(command -v "${cand%%:*}" 2>/dev/null)" || continue
    mkdir -p "$dir"
    cp -L "$src" "$dst" 2>/dev/null || continue
    case "$kind" in
      node) "$dst" -e 0 >/dev/null 2>&1 || continue ;;
      python) "$dst" -c pass >/dev/null 2>&1 || continue ;;
    esac
    if marker_readable "$dst" "$kind"; then
      export NZ_LONG_BIN="$dst" NZ_LONG_KIND="$kind"
      MARKER_READABLE=1
      return 0
    fi
  done
  return 0
}

# Skip a test that needs a readable marker when no such binary exists.
need_readable() {
  choose_long_bin
  [ "$MARKER_READABLE" -eq 1 ] || skip "no binary with a readable environment found"
}

# Run the fixture's Apple binaries (plain sleep): macOS only (ADR 0010).
need_apple_binaries() {
  need_apple_unreadable
  unset NZ_LONG_BIN NZ_LONG_KIND
}

# Why these tests once passed on macOS for the wrong reason: a negated
# `! alive pid` in the middle of a bats test never fails it, so "gone after
# clean" was never checked. The Ledger lines and not_alive prove it now.

@test "clean removes nohup and double-forked processes recorded as Owned; Decoy survives" {
  need_readable
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local noh dmn
  noh="$(cat "$WORK/nohup.pid")"
  dmn="$(cat "$WORK/daemon.pid")"
  alive "$noh"
  alive "$dmn"
  in_ledger "$noh"
  in_ledger "$dmn"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  not_alive "$noh"
  not_alive "$dmn"
  alive "$decoy"
}

@test "clean removes a setsid process recorded as Owned; Decoy survives" {
  command -v setsid >/dev/null || skip "setsid not available"
  need_readable
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local ssd
  ssd="$(cat "$WORK/setsid.pid")"
  alive "$ssd"
  in_ledger "$ssd"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  not_alive "$ssd"
  alive "$decoy"
}

@test "macOS: detached Apple binaries are not Owned, so clean leaves them" {
  need_apple_binaries
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK"
  [ "$status" -eq 0 ]
  local noh dmn
  noh="$(cat "$WORK/nohup.pid")"
  dmn="$(cat "$WORK/daemon.pid")"
  alive "$noh"
  alive "$dmn"
  # ps -E cannot read the environment of /bin/sleep: no guessing, no entry.
  ! in_ledger "$noh" || return 1
  ! in_ledger "$dmn" || return 1

  run "$NZ" clean
  [ "$status" -eq 0 ]

  alive "$noh"
  alive "$dmn"
  alive "$decoy"
  # teardown kills them, after checking they are still our sleeps.
}

@test "a detached process without the marker is not added and survives clean" {
  need_readable
  local decoy
  decoy="$(start_decoy)"

  run "$NZ" run -- bash "$FIX/detached.sh" "$WORK" scrub
  [ "$status" -eq 0 ]
  local scr noh
  scr="$(cat "$WORK/scrubbed.pid")"
  noh="$(cat "$WORK/nohup.pid")"
  alive "$scr"
  in_ledger "$noh"
  ! in_ledger "$scr" || return 1

  run "$NZ" clean
  [ "$status" -eq 0 ]

  not_alive "$noh"
  alive "$scr"
  alive "$decoy"
}

@test "an unreadable environment means the process is not added" {
  need_readable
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
  ! in_ledger "$noh" || return 1

  run "$NZ" clean
  [ "$status" -eq 0 ]

  alive "$noh"
  alive "$decoy"
}

@test "clean removes detached processes after an interrupted command" {
  need_readable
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
  in_ledger "$noh"
  in_ledger "$dmn"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  not_alive "$noh"
  not_alive "$dmn"
}

@test "an environment that cannot be opened adds no noise to the command's output" {
  command -v python3 >/dev/null || skip "python3 needed to make a socket file"
  local decoy pd
  decoy="$(start_decoy)"
  pd="$BATS_TEST_TMPDIR/fakeproc"
  mkdir -p "$pd/self" "$pd/$decoy"
  # A socket passes the -r check but cannot be opened: the same failure as
  # another user's /proc/<pid>/environ.
  # Bind by a relative name from inside the dir: a long absolute path exceeds
  # the AF_UNIX limit (104 bytes on macOS).
  (cd "$pd/$decoy" && python3 -I -c 'import socket; socket.socket(socket.AF_UNIX).bind("environ")')
  NZ_PROC_DIR="$pd" run --separate-stderr "$NZ" run -- echo quiet
  [ "$status" -eq 0 ]
  [ "$output" = "quiet" ]
  [ -z "$stderr" ]
  alive "$decoy"
}

# Count the ps calls of one command: a call per running process made every
# wrapped command wait for seconds on macOS.
@test "nz run asks ps a fixed number of times, however many processes run" {
  local shim="$BATS_TEST_TMPDIR/shim" realps
  mkdir -p "$shim"
  realps="$(command -v ps)"
  printf '#!/bin/sh\necho x >> "%s"\nexec "%s" "$@"\n' "$WORK/calls" "$realps" > "$shim/ps"
  chmod +x "$shim/ps"
  PATH="$shim:$PATH" run "$NZ" run -- true
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$WORK/calls")" -le 10 ] || { echo "ps calls: $(wc -l < "$WORK/calls")"; false; }
}

@test "macOS: a newline in an environment neither hides a marked process nor marks another" {
  local shim="$BATS_TEST_TMPDIR/shim" empty="$BATS_TEST_TMPDIR/emptyproc"
  mkdir -p "$shim" "$empty"
  # Process 11 carries the marker after a newline; 12 only shows a line that
  # claims to be process 13, and 13 does not confirm it; 14 is a zombie.
  cat > "$shim/ps" <<'SHIM'
#!/bin/sh
case " $* " in
  *" -A "*) printf '11 S node A=1\nrest NZ_MARKER=v1 B=2\n12 S node C=x\n13 S fake NZ_MARKER=v1\n14 Z node NZ_MARKER=v1\n15 S+ node NZ_MARKER=v10\n' ;;
  *" 11 "*) printf 'node A=1\nrest NZ_MARKER=v1 B=2\n' ;;
  *) echo "node C=x" ;;
esac
SHIM
  chmod +x "$shim/ps"
  PATH="$shim:$PATH" NZ_PROC_DIR="$empty" run bash -c '
    source "$1/common.sh"; source "$1/marker.sh"; NZ_MARKER_VAR=NZ_MARKER; nz_marker_pids v1' x "$BATS_TEST_DIRNAME/../bin/lib"
  [ "$status" -eq 0 ]
  [ "$output" = 11 ] || { echo "got: $output"; false; }
}
