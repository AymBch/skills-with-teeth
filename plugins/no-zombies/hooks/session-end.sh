#!/usr/bin/env bash

# no-zombies SessionEnd adapter for Claude Code (ADR 0008): reads the hook
# JSON on stdin and runs `nz clean` for its session_id. Thin on purpose: all
# logic is in nz. Always exits 0 so a failure never blocks the session ending.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  NZ_SESSION="$session" "$NZ_BIN" clean >/dev/null 2>&1
fi
exit 0
