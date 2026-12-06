#!/usr/bin/env bash

# no-zombies SessionEnd adapter for Claude Code, Copilot CLI and Codex (ADR
# 0008): reads the hook JSON on stdin and runs `nz clean` for its session_id.
# Copilot CLI stops this hook about 2 s in and Codex at 3 s, while `nz clean`
# may wait 5 s for processes to end, so on both it runs detached in its own
# process group. Thin on purpose: all logic is in nz. Always exits 0 so a
# failure never blocks the session ending; input that is not JSON is logged
# with `nz fail`.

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
  *) NZ_HOST="$host" "$NZ_BIN" fail "SessionEnd hook ($host) got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  if [[ "$host" != claude ]]; then
    (
      trap '' HUP
      set -m
      NZ_HOST="$host" NZ_SESSION="$session" "$NZ_BIN" clean </dev/null >/dev/null 2>&1 &
    )
  else
    NZ_HOST="$host" NZ_SESSION="$session" "$NZ_BIN" clean >/dev/null 2>&1
  fi
fi
exit 0
