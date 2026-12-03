#!/usr/bin/env bash
# Leak fixture: leaves processes that escape the process group of `nz run`
# and exits. Usage: detached.sh <state-dir> [scrub]
# Writes nohup.pid, setsid.pid (only if setsid exists) and daemon.pid into
# <state-dir>. With "scrub", also writes scrubbed.pid: a detached process
# whose environment no longer carries the session marker.
# Children drop stdout, stderr and fd 3 so they never hold a test runner's pipes.
dir="$1"
mode="$2"

# nohup in its own process group (job control on in a subshell).
( set -m; nohup sleep 1800 >/dev/null 2>&1 3>&- & echo $! > "$dir/nohup.pid" )

# setsid: a new session, so a new group too. The wrapper records its own pid
# and execs, so the pid stays valid even if setsid forks.
if command -v setsid >/dev/null 2>&1; then
  # shellcheck disable=SC2016  # $$ and $1 must expand in the inner shell reason: dollar signs must expand in the inner shell
  setsid bash -c 'echo $$ > "$1"; exec sleep 1750' _ "$dir/setsid.pid" >/dev/null 2>&1 3>&- &
fi

# Double-forking daemon: the middle process exits at once.
( ( set -m; sleep 1600 >/dev/null 2>&1 3>&- & echo $! > "$dir/daemon.pid" ) & )

if [ "$mode" = "scrub" ]; then
  ( set -m; env -u NZ_SESSION_MARKER sleep 1500 >/dev/null 2>&1 3>&- & echo $! > "$dir/scrubbed.pid" )
fi

# Wait until the pid files are written so tests can rely on them.
i=0
while { [ ! -s "$dir/nohup.pid" ] || [ ! -s "$dir/daemon.pid" ]; } && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
if command -v setsid >/dev/null 2>&1; then
  while [ ! -s "$dir/setsid.pid" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
  done
fi
