#!/usr/bin/env bash
# Leak fixture: leaves a dev server on a port, `sleep 1800` and a background
# child running, then exits. Usage: leak.sh <state-dir>
# Writes server.info ("<pid> <port>"), sleep.pid and child.pid into <state-dir>.
# Children drop stdout, stderr and fd 3 so they never hold a test runner's pipes.
dir="$1"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

python3 "$here/devserver.py" "$dir/server.info" >/dev/null 2>&1 3>&- &

sleep 1800 >/dev/null 2>&1 3>&- &
echo $! > "$dir/sleep.pid"

( sleep 1700 >/dev/null 2>&1 3>&- & echo $! > "$dir/child.pid" ) &

# Wait until everything is up so tests can rely on it.
i=0
while { [ ! -s "$dir/server.info" ] || [ ! -s "$dir/child.pid" ]; } && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
