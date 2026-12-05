#!/usr/bin/env bash

# honest-estimates UserPromptSubmit adapter for Claude Code (ADR 0008): reads
# the hook JSON on stdin and runs `est tick work` for its session in its cwd,
# since the agent starts working on a prompt. Prints nothing (this hook's
# output would become context) and always exits 0, so a failure never blocks.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EST_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/est"

input="$(cat)"
# The first "session_id" and "cwd" strings in the hook JSON.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"

if [[ -n "$session" ]]; then
  if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi
  "$EST_BIN" tick work --session "$session" >/dev/null 2>&1
fi
exit 0
