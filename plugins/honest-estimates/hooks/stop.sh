#!/usr/bin/env bash

# honest-estimates Stop adapter for Claude Code (ADR 0008): reads the hook JSON
# on stdin, runs `est tick idle` for its session in its cwd (the agent now
# waits for the user), then `est report --quiet` and shows its lines as one
# systemMessage. Prints nothing when there is nothing to report. Thin on
# purpose: all logic is in est. Always exits 0, so a failure never blocks.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EST_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/est"

input="$(cat)"
# The first "session_id" and "cwd" strings in the hook JSON.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" ]]; then
  if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi
  "$EST_BIN" tick idle --session "$session" >/dev/null 2>&1
  report="$("$EST_BIN" report --quiet 2>/dev/null | awk 'NF { printf "%s%s", sep, $0; sep = " | " }')"
  if [[ -n "$report" ]]; then
    report="${report//\\/\\\\}"
    report="${report//\"/\\\"}"
    printf '{"systemMessage":"%s"}\n' "$report"
  fi
fi
exit 0
