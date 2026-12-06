#!/usr/bin/env bash

# honest-estimates UserPromptSubmit adapter for Claude Code, Codex and
# Copilot CLI (ADR 0008): reads the hook JSON on stdin and runs `est tick work`
# for its session in its cwd, since the agent starts working on a prompt.
# Prints nothing (this hook's output would become context) and always exits 0,
# so a failure never blocks. Input that is not JSON is logged with `est fail`.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EST_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/est"
# The host whose hooks file called this adapter (ADR 0016); Claude Code passes
# none.
case "${1:-claude}" in
  codex|copilot) host="$1" ;;
  *) host=claude ;;
esac

input="$(cat)"
case "$input" in
  "{"*) ;;
  *) "$EST_BIN" fail "UserPromptSubmit hook ($host) got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac
# The first "session_id" and "cwd" strings in the hook JSON.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" ]]; then
  if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi
  "$EST_BIN" tick work --session "$session" --host "$host" >/dev/null 2>&1
fi
exit 0
