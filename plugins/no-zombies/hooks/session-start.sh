#!/usr/bin/env bash

# no-zombies SessionStart adapter for Claude Code, Copilot CLI and Codex (ADR
# 0008): reads the hook JSON on stdin and runs `nz sweep` for its session_id.
# The sweep records this session as live, with the hook's parent as owner
# unless NZ_SESSION_PID says otherwise, and cleans Ledgers of dead sessions.
# The parent is the agent process on Claude Code and Copilot CLI, and Codex's
# shared app-server daemon on Codex, which outlives every session: the Sweep
# never cleans a live Codex session, and SessionEnd cleans a closed one. Always exits 0 so a failure never blocks
# the session starting; input that is not JSON is logged with `nz fail`.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"
# The host whose hooks file called this adapter (ADR 0016); Claude Code passes
# none.
case "${1:-claude}" in
  codex|copilot) host="$1" ;;
  *) host=claude ;;
esac

input="$(cat)"
case "$input" in
  "{"*) ;;
  *) NZ_HOST="$host" "$NZ_BIN" fail "SessionStart hook ($host) got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  NZ_HOST="$host" NZ_SESSION="$session" NZ_SESSION_PID="${NZ_SESSION_PID:-$PPID}" "$NZ_BIN" sweep >/dev/null 2>&1
fi
exit 0
