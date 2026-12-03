#!/usr/bin/env bash
# Rebuilds docs/demo/before-after.txt from the Leak fixture, so the README demo
# cannot drift from what the tests prove. Usage: tests/demo.sh [output-file]
# Runs in a private state dir and touches only the processes it starts itself.
set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
nz="$here/../bin/nz"
out="${1:-$here/../../../docs/demo/before-after.txt}"

work="$(mktemp -d "${TMPDIR:-/tmp}/nz-demo.XXXXXX")"
pids=""

stop_all() {
  local p
  for p in $pids; do
    kill "$p" 2>/dev/null || true
  done
  pids=""
}

cleanup() {
  stop_all
  rm -rf "$work"
}
trap cleanup EXIT

export XDG_STATE_HOME="$work/state"
mkdir -p "$work/state" "$work/before" "$work/after"

alive() { if kill -0 "$1" 2>/dev/null; then echo running; else echo gone; fi; }

status() {
  # status <dir> <server-pid> <port>
  echo "dev server (port $3): $(alive "$2")"
  echo "sleep 1800:       $(alive "$(cat "$1/sleep.pid")")"
  echo "background child: $(alive "$(cat "$1/child.pid")")"
}

demo() {
  local decoy s_pid s_port a_pid a_port

  # Decoy: a process the user started themselves, outside nz.
  sleep 600 >/dev/null 2>&1 3>&- &
  decoy=$!

  echo "## Before: the agent runs the Leak fixture with no no-zombies"
  bash "$here/fixtures/leak.sh" "$work/before"
  read -r s_pid s_port < "$work/before/server.info"
  pids="$s_pid $(cat "$work/before/sleep.pid") $(cat "$work/before/child.pid")"
  echo "session ends..."
  status "$work/before" "$s_pid" "$s_port"
  stop_all # the demo removes its own "before" leftovers
  echo

  echo "## After: the same fixture, run through nz"
  export NZ_SESSION="demo-$$"
  "$nz" run -- bash "$here/fixtures/leak.sh" "$work/after" >/dev/null 2>&1
  if [ ! -s "$work/after/server.info" ]; then
    echo "demo: the fixture did not start under nz; is 'ps' usable here?" >&2
    exit 1
  fi
  read -r a_pid a_port < "$work/after/server.info"
  pids="$a_pid $(cat "$work/after/sleep.pid") $(cat "$work/after/child.pid")"
  echo '$ nz report'
  "$nz" report | grep -v '^Sockets'
  echo '$ nz clean   # runs by itself at session end'
  "$nz" clean
  sleep 1
  status "$work/after" "$a_pid" "$a_port"
  echo "Decoy (started by you): $(alive "$decoy")"
  kill "$decoy" 2>/dev/null || true
}

mkdir -p "$(dirname "$out")"
demo | tee "$out"
