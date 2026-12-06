#!/usr/bin/env bash

# honest-estimates Stop adapter for Claude Code and Codex (ADR 0008), whose
# Stop input and answers are the same. Reads the hook JSON on stdin, in its
# cwd:
# 1. Unless Claude is already continuing from a Stop block, pipes the reply
#    (last_assistant_message) to `est check`. A broken rule blocks the stop
#    once with est's reason; the agent keeps working, so no idle tick.
#    Any other exit lets the reply through and is logged with `est fail`
#    (ADR 0007).
# 2. Runs `est tick idle` (the agent now waits for the user), then
#    `est report --quiet`, and shows its lines as one systemMessage.
# Prints nothing when there is nothing to say. Always exits 0.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EST_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/est"
# The host whose hooks file called this adapter (ADR 0016); Claude Code passes
# none.
case "${1:-claude}" in
  codex|copilot) host="$1" ;;
  *) host=claude ;;
esac

# JSON-escape stdin into one line (backslash, quote, control characters).
json_escape() {
  awk '{ gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, " "); gsub(/\r/, ""); printf "%s%s", sep, $0; sep = "\\n" }'
}

# Print the decoded string value of the first "last_assistant_message" key.
# Exits non-zero when it is missing or not a string.
reply_text() {
  awk '
    { buf = buf $0 "\n" }
    END {
      k = "\"last_assistant_message\""
      i = index(buf, k)
      if (!i) exit 3
      rest = substr(buf, i + length(k))
      sub(/^[ \t\r\n]*:[ \t\r\n]*/, "", rest)
      if (substr(rest, 1, 1) != "\"") exit 3
      rest = substr(rest, 2)
      out = ""
      while (match(rest, /[\\"]/)) {
        out = out substr(rest, 1, RSTART - 1)
        c = substr(rest, RSTART, 1)
        if (c == "\"") { printf "%s", out; exit 0 }
        e = substr(rest, RSTART + 1, 1)
        if (e == "n") out = out "\n"
        else if (e == "t") out = out "\t"
        else if (e == "u") { out = out "?"; rest = substr(rest, RSTART + 6); continue }
        else if (e != "r") out = out e
        rest = substr(rest, RSTART + 2)
      }
      exit 3
    }'
}

input="$(cat)"
# The first "session_id" and "cwd" strings in the hook JSON.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"
if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi

if ! printf '%s\n' "$input" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  if reply="$(printf '%s\n' "$input" | reply_text)"; then
    reason="$(printf '%s\n' "$reply" | "$EST_BIN" check 2>/dev/null)"
    rc=$?
    if [[ "$rc" -eq 1 && -n "$reason" ]]; then
      printf '{"decision":"block","reason":"%s"}\n' "$(printf '%s\n' "$reason" | json_escape)"
      exit 0
    elif [[ "$rc" -ne 0 ]]; then
      "$EST_BIN" fail "est check exited $rc" >/dev/null 2>&1
    fi
  fi
fi

if [[ -n "$session" ]]; then
  "$EST_BIN" tick idle --session "$session" --host "$host" >/dev/null 2>&1
fi
report="$("$EST_BIN" report --quiet 2>/dev/null | awk 'NF { printf "%s%s", sep, $0; sep = " | " }')"
if [[ -n "$report" ]]; then
  printf '{"systemMessage":"%s"}\n' "$(printf '%s\n' "$report" | json_escape)"
fi
exit 0
