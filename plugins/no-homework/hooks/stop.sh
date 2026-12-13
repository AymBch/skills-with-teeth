#!/usr/bin/env bash

# no-homework Stop adapter for Claude Code (ADR 0008): it only translates the
# hook JSON into `hw check` and the answer back. Reads the Stop JSON on stdin:
# 1. Pipes last_assistant_message to `hw check`, with the session and the
#    transcript path. A reply that hands a step to the user is blocked once
#    with hw's message. When the host says the agent is already continuing
#    from a block (stop_hook_active), the reply passes (--continuing).
# 2. A pass with something to say (a Handoff or a block this turn) prints hw's
#    end-of-turn line as one systemMessage.
# Any hw exit other than pass or block, non-JSON input or a missing reply lets
# the reply through; hw errors are logged with `hw fail` and show in the next
# `hw report` (ADR 0007). Always exits 0.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HW_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/hw"

# JSON-escape stdin into one line (backslash, quote, control characters).
json_escape() {
  awk '{ gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, " "); gsub(/\r/, ""); printf "%s%s", sep, $0; sep = "\\n" }'
}

# Print the decoded string value of the first key $1 on stdin. Exits non-zero
# when it is missing or not a string.
json_string() {
  awk -v key="$1" '
    { buf = buf $0 "\n" }
    END {
      k = "\"" key "\""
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
case "$input" in
  "{"*) ;;
  *) "$HW_BIN" fail "Stop hook got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"
transcript="$(printf '%s\n' "$input" | sed -n 's/.*"transcript_path"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"
if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi

reply="$(printf '%s\n' "$input" | json_string last_assistant_message)" || exit 0

args=(check --host claude)
[[ -n "$session" ]] && args+=(--session "$session")
[[ -n "$transcript" ]] && args+=(--transcript "$transcript")
if printf '%s\n' "$input" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  args+=(--continuing)
fi

out="$(printf '%s\n' "$reply" | "$HW_BIN" "${args[@]}" 2>/dev/null)"
rc=$?
if [[ "$rc" -eq 1 && -n "$out" ]]; then
  printf '{"decision":"block","reason":"%s"}\n' "$(printf '%s\n' "$out" | json_escape)"
elif [[ "$rc" -ne 0 ]]; then
  "$HW_BIN" fail "hw check exited $rc" >/dev/null 2>&1
elif [[ -n "$out" ]]; then
  printf '{"systemMessage":"%s"}\n' "$(printf '%s\n' "$out" | json_escape)"
fi
exit 0
