#!/usr/bin/env bash

# honest-estimates Stop adapter for Claude Code, Codex and Copilot CLI (ADR
# 0008), whose Stop answers are the same. Reads the hook JSON on stdin, in its
# cwd:
# 1. Unless the agent is already continuing from a Stop block, pipes the reply
#    to `est check`: last_assistant_message, or on Copilot CLI, which sends no
#    reply text, the last final answer in its transcript. A broken rule blocks
#    the stop once with est's reason; the agent keeps working, so no idle tick.
#    Any other exit lets the reply through and is logged with `est fail`
#    (ADR 0007).
# 2. Runs `est tick idle` (the agent now waits for the user), then
#    `est report --quiet`, and shows its lines as one systemMessage.
# On Claude Code in a headless session (`est mode`) step 1 and the report are
# skipped, so it never blocks and prints nothing, but the idle tick still runs.
# Prints nothing when there is nothing to say. Always exits 0; input that is
# not JSON is logged with `est fail`.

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

# Print the reply of this turn from Copilot CLI's transcript (JSONL) at
# transcript_path: the content of the last assistant.message after the last
# user.message, when it is a final answer and its turn has ended
# (docs/hosts/copilot.md). Copilot writes these lines just after this hook
# starts, so wait up to 3 s for them. The format is Copilot's own; when it
# changes, this prints nothing and the check is skipped.
copilot_reply() {
  local transcript line tries=0
  transcript="$(printf '%s\n' "$input" | sed -n 's/.*"transcript_path"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"
  [[ -f "$transcript" ]] || return 3
  while :; do
    line="$(awk '
      /^\{"type":"user\.message"/ { reply = ""; ended = 0 }
      /^\{"type":"assistant\.message"/ { reply = index($0, "\"phase\":\"final_answer\"") ? $0 : ""; ended = 0 }
      /^\{"type":"assistant\.turn_end"/ { ended = 1 }
      END { if (ended && reply != "") print reply }' "$transcript")"
    [[ -n "$line" ]] && break
    tries=$((tries + 1))
    [[ "$tries" -lt 30 ]] || return 3
    sleep 0.1
  done
  printf '%s\n' "$line" | json_string content
}

input="$(cat)"
case "$input" in
  "{"*) ;;
  *) "$EST_BIN" fail "Stop hook ($host) got input that is not JSON" >/dev/null 2>&1; exit 0 ;;
esac
# The first "session_id" and "cwd" strings in the hook JSON.
session="$(printf '%s\n' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9._-][A-Za-z0-9._-]*\)".*/\1/p' | head -n 1)"
cwd="$(printf '%s\n' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p' | head -n 1)"
if [[ -n "$cwd" && -d "$cwd" ]]; then cd "$cwd" 2>/dev/null || exit 0; fi

headless=0
if [[ "$host" == claude && "$("$EST_BIN" mode 2>/dev/null)" == headless ]]; then headless=1; fi

if [[ "$headless" -eq 0 ]] && ! printf '%s\n' "$input" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  if reply="$(printf '%s\n' "$input" | json_string last_assistant_message)" ||
     { [[ "$host" == copilot ]] && reply="$(copilot_reply)"; }; then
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
[[ "$headless" -eq 0 ]] || exit 0
report="$("$EST_BIN" report --quiet 2>/dev/null | awk 'NF { printf "%s%s", sep, $0; sep = " | " }')"
if [[ -n "$report" ]]; then
  printf '{"systemMessage":"%s"}\n' "$(printf '%s\n' "$report" | json_escape)"
fi
exit 0
