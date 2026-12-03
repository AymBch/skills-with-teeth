#!/usr/bin/env bash

# no-zombies Stop adapter for Claude Code (ADR 0008): reads the hook JSON on
# stdin, runs `nz report --quiet` for its session_id and, when that prints a
# line, shows it as a systemMessage. Prints nothing when all is clean. Thin on
# purpose: all logic is in nz. Always exits 0 so a failure never blocks Claude.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  line="$(NZ_SESSION="$session" "$NZ_BIN" report --quiet 2>/dev/null | head -n 1)"
  if [[ -n "$line" ]]; then
    line="${line//\\/\\\\}"
    line="${line//\"/\\\"}"
    printf '{"systemMessage":"%s"}\n' "$line"
  fi
fi
exit 0
