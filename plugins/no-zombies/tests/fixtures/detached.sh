#!/usr/bin/env bash
# Leak fixture: leaves processes that escape the process group of `nz run`
# and exits. Usage: detached.sh <state-dir> [scrub]
# Writes nohup.pid, setsid.pid (only if setsid exists) and daemon.pid into
# <state-dir>. With "scrub", also writes scrubbed.pid: a detached process
# whose environment no longer carries the session marker.
# The long-running binary is `sleep` unless NZ_LONG_BIN (a path) and
# NZ_LONG_KIND (node or python) name another one; macOS cannot read the
# environment of Apple binaries such as sleep (ADR 0010).
# Children drop stdout, stderr and fd 3 so they never hold a test runner's pipes.
dir="$1"
mode="$2"

# Fill LC with the long-running command for <seconds>.
long_cmd() {
  LC=(sleep "$1")
  case "${NZ_LONG_KIND:-}" in
    node) LC=("$NZ_LONG_BIN" -e "setTimeout(function(){},$1*1000)") ;;
    python) LC=("$NZ_LONG_BIN" -c "import time; time.sleep($1)") ;;
  esac
}

# nohup in its own process group (job control on in a subshell).
long_cmd 1800
( set -m; nohup "${LC[@]}" >/dev/null 2>&1 3>&- & echo $! > "$dir/nohup.pid" )

# setsid: a new session, so a new group too. The wrapper records its own pid
# and execs, so the pid stays valid even if setsid forks.
if command -v setsid >/dev/null 2>&1; then
  long_cmd 1750
  # shellcheck disable=SC2016  # reason: $$ and $1 must expand in the inner shell, not here
  setsid bash -c 'echo $$ > "$1"; shift; exec "$@"' _ "$dir/setsid.pid" "${LC[@]}" >/dev/null 2>&1 3>&- &
fi

# Double-forking daemon: the middle process exits at once.
long_cmd 1600
( ( set -m; "${LC[@]}" >/dev/null 2>&1 3>&- & echo $! > "$dir/daemon.pid" ) & )

if [ "$mode" = "scrub" ]; then
  long_cmd 1500
  ( set -m; env -u NZ_SESSION_MARKER "${LC[@]}" >/dev/null 2>&1 3>&- & echo $! > "$dir/scrubbed.pid" )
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
