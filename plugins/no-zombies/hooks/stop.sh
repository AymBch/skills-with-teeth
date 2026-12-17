#!/usr/bin/env bash

# no-zombies Stop adapter for Claude Code, Copilot CLI and Codex (ADR 0008):
# reads the hook JSON on stdin, runs `nz report --quiet` for its session_id
# and, when that prints a line, shows it as a systemMessage (Copilot CLI does
# not show it). Prints nothing when all is clean or, on Claude Code, when the
# session is headless (`nz mode`). Thin on purpose: all logic is in nz.
# Always exits 0 so a failure never blocks the agent; input that is not JSON
# is logged with `nz fail`.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"
# The host whose hooks file called this adapter (ADR 0016); Claude Code passes
# none.
case "${1:-claude}" in
  codex|copilot) host="$1" ;;
  *) host=claude ;;
esac

input="$(cat)"
# A headless Claude Code session (`claude -p`, the Agent SDK) gets no report
# line: nobody reads it there. Other hosts ignore the mode.
if [[ "$host" == claude && "$("$NZ_BIN" mode 2>/dev/null)" == headless ]]; then
  exit 0
fi
case "$input" in
  "{"*) ;;
  *) NZ_HOST="$host" "$NZ_BIN" fail "Stop hook ($host) got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac

# The first "session_id" string in the hook JSON, only if it is a plain id.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" && "$session" != "." && "$session" != ".." ]]; then
  line="$(NZ_HOST="$host" NZ_SESSION="$session" "$NZ_BIN" report --quiet 2>/dev/null | head -n 1)"
  if [[ -n "$line" ]]; then
    line="${line//\\/\\\\}"
    line="${line//\"/\\\"}"
    printf '{"systemMessage":"%s"}\n' "$line"
  fi
fi
exit 0
