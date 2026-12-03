#!/usr/bin/env bats

# Suspects (ADR 0002, 0010): listed with evidence, never removed by `nz clean`,
# removed only by `nz kill-suspect <id> --yes`. Driven through the nz CLI.
#
# Leak fixture: a parentless, no-TTY process (a server on a port, or a sleep),
# made by the helper script written in setup. Decoy: an ordinary sleep started
# by the test, as if by the user; it is a child of the test, so it is not
# parentless, and it must survive every path here.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="suspect-session-$$"
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK" "$BATS_TEST_TMPDIR/shim"
  SPAWN="$BATS_TEST_TMPDIR/spawn.py"
  # Detach twice and leave the controlling terminal (setsid), so the result is
  # parentless (PPID 1) and has no TTY even when bats runs in a terminal.
  # Writes "<pid> <port>" to argv[2] before it becomes `sleep 4711` or a
  # server.
  cat > "$SPAWN" <<'PY'
import http.server
import os
import signal
import socketserver
import sys

mode, out = sys.argv[1], sys.argv[2]
pid = os.fork()
if pid:
    os.waitpid(pid, 0)
    sys.exit(0)
os.setsid()
if os.fork():
    os._exit(0)
os.closerange(0, 256)
os.open(os.devnull, os.O_RDWR)
os.dup2(0, 1)
os.dup2(0, 2)
if mode == "serve":
    # TCPServer, not HTTPServer: HTTPServer's bind does a reverse DNS lookup
    # that can stall for many seconds on CI runners.
    server = socketserver.TCPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
    port = server.server_address[1]
else:
    port = 0
with open(out + ".tmp", "w") as f:
    f.write("%d %d\n" % (os.getpid(), port))
os.rename(out + ".tmp", out)
# A bounded lifetime: the fixture dies by itself even where teardown can't run
# `ps` (some sandboxes). The alarm survives the exec into sleep.
signal.alarm(120)
if mode == "serve":
    server.serve_forever()
os.execvp("sleep", ["sleep", "4711"])
PY
  # A ps that lies on request: SHIM_PID's column SHIM_FIELD becomes SHIM_VALUE
  # in the process table (3 = uid, 4 = tty), and SHIM_NOENV hides every
  # environment (`ps -E` prints nothing).
  cat > "$BATS_TEST_TMPDIR/shim/ps" <<SHIM
#!/bin/sh
real="$(command -v ps)"
for a in "\$@"; do
  if [ "\$a" = "-E" ] && [ -n "\$SHIM_NOENV" ]; then exit 0; fi
done
if [ -n "\$SHIM_PID" ]; then
  case " \$* " in
    *" uid= "*)
      "\$real" "\$@" | awk -v p="\$SHIM_PID" -v f="\$SHIM_FIELD" -v v="\$SHIM_VALUE" '\$1 == p { \$f = v } 1'
      exit 0
      ;;
  esac
fi
exec "\$real" "\$@"
SHIM
  chmod +x "$BATS_TEST_TMPDIR/shim/ps"
}

# Fixtures must never depend on `ps` to be cleaned up: children are reaped,
# and parentless fixtures self-expire after 120 s.
# Kill only what this test created, and only while it is still what it was:
# a `sleep 4711`, or the helper script's server.
teardown() {
  local pid
  # Our own unreaped children: their PIDs can't be reused yet, so kill and reap
  # them without asking `ps` (blocked in some sandboxes, where the check below
  # would otherwise leak them).
  if [ -f "$WORK/children" ]; then
    while read -r pid; do
      safe_pid "$pid" || continue
      kill -KILL "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
    done < "$WORK/children"
  fi
  if [ -f "$WORK/spawned" ]; then
    while read -r pid; do
      case "$pid" in '' | *[!0-9]*) continue ;; esac
      case "$(ps -o command= -p "$pid" 2>/dev/null)" in
        "sleep 4711"* | "sleep 4712"* | *"$SPAWN"*) kill -KILL "$pid" 2>/dev/null || true ;;
      esac
    done < "$WORK/spawned"
  fi
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

# `[[ ]]` does not fail a bats test on macOS bash 3.2, so output checks use
# these (extended regex, explicit status).
says() {
  printf '%s\n' "$output" | grep -Eq -- "$1" || { echo "output lacks: $1" >&2; return 1; }
}
never_says() {
  if printf '%s\n' "$output" | grep -Eq -- "$1"; then
    echo "output has: $1" >&2
    return 1
  fi
}

# A bare `! alive` in the middle of a bats test asserts nothing.
not_alive() {
  if alive "$1"; then
    echo "pid $1 is still alive" >&2
    return 1
  fi
}

in_ledger() {
  local f="$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  [ -f "$f" ] || return 1
  awk -F'\t' -v p="$1" '$2 == p { f = 1 } END { exit !f }' "$f"
}

# nz with every environment unreadable: `ps -E` prints nothing (the shim) and
# there is no /proc to read, as for an Apple binary on macOS (ADR 0010).
nz_blind() {
  mkdir -p "$BATS_TEST_TMPDIR/emptyproc"
  SHIM_NOENV=1 NZ_PROC_DIR="$BATS_TEST_TMPDIR/emptyproc" PATH="$BATS_TEST_TMPDIR/shim:$PATH" "$NZ" "$@"
}

# Wait for the helper's pid file, record the pid for teardown, set SPAWNED to
# it (no subshell: skip must reach bats).
# Skips the test where nothing adopts an orphan as PPID 1.
await_spawn() {
  local file="$1" i=0 pid ppid
  while [ ! -s "$file" ] && [ "$i" -lt 300 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  [ -s "$file" ]
  pid="$(cut -d' ' -f1 "$file")"
  printf '%s\n' "$pid" >> "$WORK/spawned"
  i=0
  while [ "$i" -lt 50 ]; do
    ppid="$(ps -o ppid= -p "$pid" | tr -d ' ')"
    [ "$ppid" = 1 ] && break
    sleep 0.1
    i=$((i + 1))
  done
  [ "$ppid" = 1 ] || skip "orphans are not adopted by PID 1 here"
  SPAWNED="$pid"
}

# Start the Decoy in the test's own shell (no command substitution), so it
# stays a child of the test: not parentless. Sets DECOY to its pid.
child_decoy() {
  sleep 4712 >/dev/null 2>&1 3>&- &
  DECOY=$!
  printf '%s\n' "$DECOY" >> "$WORK/spawned"
  printf '%s\n' "$DECOY" >> "$WORK/children"
}

# Start a parentless no-TTY process of the given kind (sleep or serve) outside
# nz, as an earlier session would have left it. Sets SPAWNED to its pid.
leak() {
  python3 "$SPAWN" "$1" "$WORK/$1.pid" >/dev/null 2>&1 3>&-
  await_spawn "$WORK/$1.pid"
}

@test "report lists a parentless no-TTY server on a port and a sleep, with evidence" {
  command -v lsof >/dev/null || skip "lsof not available"
  local srv slp port
  leak serve
  srv="$SPAWNED"
  leak sleep
  slp="$SPAWNED"
  port="$(cut -d' ' -f2 "$WORK/serve.pid")"

  run "$NZ" report
  [ "$status" -eq 0 ]
  says "Suspect: $srv .*listening on port $port"
  says "Suspect: $slp .*matches short list \(sleep\)"
  says "nz kill-suspect <id> --yes"
}

@test "nz clean never touches a Suspect; it stays alive and listed" {
  local slp decoy
  leak sleep
  slp="$SPAWNED"
  child_decoy
  decoy="$DECOY"

  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$slp"
  alive "$decoy"

  run "$NZ" report
  says "Suspect: $slp "
}

@test "kill-suspect without --yes removes nothing; with --yes it removes only that Suspect" {
  local slp decoy
  leak sleep
  slp="$SPAWNED"
  child_decoy
  decoy="$DECOY"

  run "$NZ" kill-suspect "$slp"
  [ "$status" -ne 0 ]
  alive "$slp"

  run "$NZ" kill-suspect "$slp" --yes
  [ "$status" -eq 0 ]
  not_alive "$slp"
  alive "$decoy"
}

@test "kill-suspect refuses a pid that is not a Suspect, even with --yes" {
  local decoy
  child_decoy
  decoy="$DECOY"

  run "$NZ" kill-suspect "$decoy" --yes
  [ "$status" -ne 0 ]
  alive "$decoy"

  run "$NZ" kill-suspect 1 --yes
  [ "$status" -ne 0 ]

  run "$NZ" kill-suspect nonsense --yes
  [ "$status" -eq 2 ]
}

@test "Decoy: a child of the user is not listed, and survives clean and kill-suspect" {
  local decoy slp
  child_decoy
  decoy="$DECOY"
  leak sleep
  slp="$SPAWNED"

  run "$NZ" report
  [ "$status" -eq 0 ]
  never_says "Suspect: $decoy "

  run "$NZ" clean
  run "$NZ" kill-suspect "$slp" --yes
  [ "$status" -eq 0 ]
  alive "$decoy"
}

@test "Decoy: a parentless process with a TTY is not listed and is refused" {
  local slp
  leak sleep
  slp="$SPAWNED"

  SHIM_PID="$slp" SHIM_FIELD=4 SHIM_VALUE=ttys001 PATH="$BATS_TEST_TMPDIR/shim:$PATH" run "$NZ" report
  [ "$status" -eq 0 ]
  never_says "Suspect: $slp "

  SHIM_PID="$slp" SHIM_FIELD=4 SHIM_VALUE=ttys001 PATH="$BATS_TEST_TMPDIR/shim:$PATH" run "$NZ" kill-suspect "$slp" --yes
  [ "$status" -ne 0 ]
  alive "$slp"
}

@test "another user's parentless process is never listed or touched" {
  local slp
  leak sleep
  slp="$SPAWNED"

  # The process table says the owner is root (uid 0).
  SHIM_PID="$slp" SHIM_FIELD=3 SHIM_VALUE=0 PATH="$BATS_TEST_TMPDIR/shim:$PATH" run "$NZ" report
  [ "$status" -eq 0 ]
  never_says "Suspect: $slp "

  SHIM_PID="$slp" SHIM_FIELD=3 SHIM_VALUE=0 PATH="$BATS_TEST_TMPDIR/shim:$PATH" run "$NZ" kill-suspect "$slp" --yes
  [ "$status" -ne 0 ]
  alive "$slp"

  # Root's own parentless processes (launchd, init) are not listed either.
  run "$NZ" report
  never_says "Suspect: 1 "
}

@test "environment unreadable: a parentless process started during nz run is a Suspect with that evidence" {
  local slp

  run nz_blind run -- python3 "$SPAWN" sleep "$WORK/sleep.pid"
  [ "$status" -eq 0 ]
  await_spawn "$WORK/sleep.pid"
  slp="$SPAWNED"
  # Unreadable, so not Owned (ADR 0010).
  ! in_ledger "$slp" || return 1

  run nz_blind report
  [ "$status" -eq 0 ]
  says "Suspect: $slp .*started during nz run at .*, environment unreadable"

  run nz_blind clean
  alive "$slp"

  run nz_blind kill-suspect "$slp"
  [ "$status" -ne 0 ]
  alive "$slp"

  run nz_blind kill-suspect "$slp" --yes
  [ "$status" -eq 0 ]
  not_alive "$slp"
}

@test "a parentless process started before any nz run gets no nz run evidence" {
  local slp
  leak sleep
  slp="$SPAWNED"

  run nz_blind report
  [ "$status" -eq 0 ]
  says "Suspect: $slp "
  never_says "started during nz run"
}

@test "macOS: a detached Apple sleep from nz run is a Suspect, not Owned" {
  need_apple_unreadable
  local slp
  run "$NZ" run -- python3 "$SPAWN" sleep "$WORK/sleep.pid"
  [ "$status" -eq 0 ]
  await_spawn "$WORK/sleep.pid"
  slp="$SPAWNED"
  ! in_ledger "$slp" || return 1

  run "$NZ" report
  says "Suspect: $slp .*started during nz run at .*, environment unreadable"
}
