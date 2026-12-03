#!/usr/bin/env bash

# no-zombies SessionStart adapter for Claude Code (ADR 0008): reads the hook
# JSON on stdin and runs `nz sweep` for its session_id. The sweep records this
# session as live, with the hook's parent (the Claude Code process) as owner
# unless NZ_SESSION_PID says otherwise, and cleans Ledgers of dead sessions.
# Always exits 0 so a failure never blocks the session starting.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  NZ_SESSION="$session" NZ_SESSION_PID="${NZ_SESSION_PID:-$PPID}" "$NZ_BIN" sweep >/dev/null 2>&1
fi
exit 0
