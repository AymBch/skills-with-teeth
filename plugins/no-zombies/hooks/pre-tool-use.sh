#!/usr/bin/env bash

# no-zombies PreToolUse adapter for Claude Code, Copilot CLI and Codex (ADR
# 0007, 0008), which take the same answers: Copilot CLI also applies a rewrite
# with no permissionDecision and keeps its approval prompt
# (docs/hosts/copilot.md). Codex applies a rewrite only with
# permissionDecision "allow", which skips the user's approval prompt
# (docs/hosts/codex.md), so on Codex the adapter only denies and never
# rewrites.
#
# Reads the hook JSON on stdin and, for a Bash tool call, answers with the
# same command rewritten to run through `nz run`:
#   NZ_SESSION=<session_id> '<nz>' run -- bash -c '<original command>'
# Fails open (ADR 0007): on any problem it prints nothing and exits 0, so the
# original command runs unchanged, and it appends one line to
# <Ledger dir>/wrap-failures.log for the next report. A tool other than Bash
# is not a failure: nothing is printed and nothing is logged. The same for one
# plain gh read or git commit (plain below), which stays as it was written.
#
# There is no jq at runtime, so one awk program decodes the JSON string
# values it needs (all escapes, \u included), quotes the command for the
# shell and encodes the answer. It runs under LC_ALL=C so text is bytes.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NZ_BIN="$(cd "$HOOK_DIR/../bin" && pwd)/nz"
# The host whose hooks file called this adapter (ADR 0016); Claude Code passes
# none.
case "${1:-claude}" in
  codex|copilot) host="$1" ;;
  *) host=claude ;;
esac

# Append "<epoch> <tab> <reason>" to the wrap failure log. Never fails the hook.
log_failure() {
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$HOOK_DIR/../bin/lib/common.sh" 2>/dev/null || return 0
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$HOOK_DIR/../bin/lib/ledger.sh" 2>/dev/null || return 0
  nz_log_wrap_failure "$1"
  return 0
}

# shellcheck disable=SC2016  # reason: single-quoted awk program, no shell expansion wanted
AWK_PROGRAM='
function fail(msg) { err = msg; return "" }
function ws() { while (i <= n && index(" \t\r\n", substr(s, i, 1)) > 0) i++ }
function chr(c) { return sprintf("%c", c) }
function hex4(  k, d, v) {
  if (i + 3 > n) { fail("short \\u escape"); return -1 }
  v = 0
  for (k = 0; k < 4; k++) {
    d = index("0123456789abcdef", tolower(substr(s, i + k, 1)))
    if (d == 0) { fail("bad \\u escape"); return -1 }
    v = v * 16 + d - 1
  }
  i += 4
  return v
}
function utf8(cp) {
  if (cp < 128) return chr(cp)
  if (cp < 2048) return chr(192 + int(cp / 64)) chr(128 + cp % 64)
  if (cp < 65536) return chr(224 + int(cp / 4096)) chr(128 + int(cp / 64) % 64) chr(128 + cp % 64)
  return chr(240 + int(cp / 262144)) chr(128 + int(cp / 4096) % 64) chr(128 + int(cp / 64) % 64) chr(128 + cp % 64)
}
# Decode the JSON string starting at s[i] (a double quote). Sets err on error.
function pstr(  r, c, e, cp, lo) {
  if (substr(s, i, 1) != "\"") { fail("expected a string"); return "" }
  i++
  r = ""
  while (i <= n) {
    c = substr(s, i, 1)
    if (c == "\"") { i++; return r }
    if (c != "\\") { r = r c; i++; continue }
    e = substr(s, i + 1, 1)
    i += 2
    if (e == "n") r = r "\n"
    else if (e == "t") r = r "\t"
    else if (e == "r") r = r "\r"
    else if (e == "b") r = r chr(8)
    else if (e == "f") r = r chr(12)
    else if (e == "\"" || e == "\\" || e == "/") r = r e
    else if (e == "u") {
      cp = hex4()
      if (err != "") return ""
      if (cp >= 55296 && cp < 56320) {
        if (substr(s, i, 2) != "\\u") { fail("lone surrogate"); return "" }
        i += 2
        lo = hex4()
        if (err != "") return ""
        if (lo < 56320 || lo > 57343) { fail("bad surrogate pair"); return "" }
        cp = 65536 + (cp - 55296) * 1024 + (lo - 56320)
      } else if (cp >= 56320 && cp < 57344) { fail("lone surrogate"); return "" }
      if (cp == 0) { fail("NUL in string"); return "" }
      r = r utf8(cp)
    } else { fail("bad escape"); return "" }
  }
  fail("unterminated string")
  return ""
}
function jesc(t,  k, c, o) {
  o = ""
  for (k = 1; k <= length(t); k++) {
    c = substr(t, k, 1)
    if (c == "\"") o = o "\\\""
    else if (c == "\\") o = o "\\\\"
    else if (c == "\n") o = o "\\n"
    else if (c == "\r") o = o "\\r"
    else if (c == "\t") o = o "\\t"
    else if (ord[c] < 32) o = o sprintf("\\u%04x", ord[c])
    else o = o c
  }
  return o
}
# Keep a scalar tool_input field (not the command) as an encoded JSON value,
# last duplicate wins, so updatedInput carries it unchanged.
function keep(path, enc,  key) {
  if (path !~ /^tool_input\.[^.[]+$/) return
  key = substr(path, 12)
  if (key == "command") return
  if (!(key in kept)) order[++nkept] = key
  kept[key] = enc
}
function record(path, v) {
  if (path == "session_id") { sid = v; have_sid = 1 }
  else if (path == "tool_name") { tool = v; have_tool = 1 }
  else if (path == "tool_input.command") { cmd = v; have_cmd = 1 }
  else keep(path, "\"" jesc(v) "\"")
}
function pval(path,  c, key, v, j) {
  if (err != "") return
  if (++depth > 64) { fail("nested too deep"); return }
  ws()
  c = substr(s, i, 1)
  if (c == "{") {
    i++; ws()
    if (substr(s, i, 1) == "}") i++
    else while (err == "") {
      ws(); key = pstr(); if (err != "") break
      ws()
      if (substr(s, i, 1) != ":") { fail("expected a colon"); break }
      i++
      pval(path == "" ? key : path "." key)
      if (err != "") break
      ws(); c = substr(s, i, 1); i++
      if (c == "}") break
      if (c != ",") { fail("expected a comma or closing brace"); break }
    }
  } else if (c == "[") {
    i++; ws()
    if (substr(s, i, 1) == "]") i++
    else while (err == "") {
      pval(path "[]")
      if (err != "") break
      ws(); c = substr(s, i, 1); i++
      if (c == "]") break
      if (c != ",") { fail("expected a comma or closing bracket"); break }
    }
  } else if (c == "\"") {
    v = pstr()
    if (err == "") record(path, v)
  } else {
    j = i
    while (i <= n && index(",}] \t\r\n", substr(s, i, 1)) == 0) i++
    if (i == j) fail("unexpected character")
    else if (path ~ /^tool_input\.[^.[]+$/) {
      v = substr(s, j, i - j)
      if (v ~ /^(true|false|null|-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?)$/) keep(path, v)
      else fail("bad value in tool_input")
    }
  }
  depth--
}
# One plain gh read (run list|view, pr list|view, repo view) or git commit: plain words and quoted
# strings only, nothing chained, redirected, expanded or in the background.
function plain(t,  word) {
  word = "([^][;&|`$()<>\"\\\\{}*?~#" SQ " \t\r\n]|\"[^\"`$\\\\]*\"|" SQ "[^" SQ "]*" SQ ")+"
  return kept["run_in_background"] != "true" && t ~ ("^(gh (run list|run view|pr list|pr view|repo view)|git commit)( +" word ")* *$")
}
function sq(t,  p, o) {
  o = ""
  while ((p = index(t, SQ)) > 0) { o = o substr(t, 1, p - 1) SQ "\\" SQ SQ; t = substr(t, p + 1) }
  return SQ o t SQ
}
BEGIN {
  SQ = sprintf("%c", 39)
  for (k = 1; k < 256; k++) ord[sprintf("%c", k)] = k
  # Deny mode: encode the reason (from the environment) as the deny answer.
  if (mode == "deny") {
    printf "{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"%s\"}}\n", jesc(ENVIRON["NZ_HOOK_REASON"])
    exit 0
  }
}
{ s = s $0 "\n" }
END {
  # exit in BEGIN still runs END: the deny answer is already printed.
  if (mode == "deny") exit 0
  n = length(s); i = 1
  pval("")
  if (err == "") { ws(); if (i <= n) fail("trailing text after the JSON") }
  if (err != "") { print "invalid hook JSON: " err > "/dev/stderr"; exit 1 }
  if (!have_tool) { print "no tool_name" > "/dev/stderr"; exit 1 }
  if (tool != "Bash") exit 3
  if (!have_sid || !have_cmd) { print "no session_id or tool_input.command" > "/dev/stderr"; exit 1 }
  if (sid !~ /^[A-Za-z0-9._-]+$/ || sid == "." || sid == "..") { print "unsafe session_id" > "/dev/stderr"; exit 1 }
  if (cmd == "") exit 3
  # Raw mode: print the decoded command for `nz check`, nothing else.
  if (mode == "raw") { printf "%s", cmd; exit 0 }
  # Left as written, since it leaves nothing to clean up: a sandbox lets gh out only by its first
  # words, and a quoted <name@host> in a commit message reads as a redirect once it is quoted again.
  if (plain(cmd)) exit 3
  # Fail open: NZ_FAIL_OPEN makes nz run the command unrecorded when it cannot
  # record it; with no executable nz the original command runs as is.
  wrapped = "if [ -x " sq(nz) " ]; then NZ_FAIL_OPEN=1 NZ_SESSION=" sid " " sq(nz) " run -- bash -c " sq(cmd) "; else bash -c " sq(cmd) "; fi"
  extra = ""
  for (k = 1; k <= nkept; k++) extra = extra ",\"" jesc(order[k]) "\":" kept[order[k]]
  # No permissionDecision: only updatedInput, so permission prompts and deny
  # rules still apply to the rewritten command.
  printf "{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"updatedInput\":{\"command\":\"%s\"%s}}}\n", jesc(wrapped), extra
}
'

main() {
  local out rc err_file reason input raw msg crc
  input="$(cat)"
  # Prevention rules first: a denied command is never wrapped. Any other
  # outcome of the check, an error included, fails open to the wrap.
  if raw="$(LC_ALL=C awk -v mode=raw "$AWK_PROGRAM" <<< "$input" 2>/dev/null)" && [[ -n "$raw" ]]; then
    msg="$(NZ_HOST="$host" "$NZ_BIN" check -- "$raw" 2>/dev/null)"
    crc=$?
    if [[ "$crc" -eq 2 ]]; then
      NZ_HOOK_REASON="$msg" LC_ALL=C awk -v mode=deny "$AWK_PROGRAM" </dev/null
      return 0
    fi
  fi
  [[ "$host" != codex ]] || return 0
  err_file="$(mktemp "${TMPDIR:-/tmp}/nz-hook.XXXXXX" 2>/dev/null)" || err_file=/dev/null
  out="$(LC_ALL=C awk -v nz="$NZ_BIN" "$AWK_PROGRAM" <<< "$input" 2>"$err_file")"
  rc=$?
  case "$rc" in
    0)
      if [[ -n "$out" ]]; then
        printf '%s\n' "$out"
      else
        log_failure "wrap produced no output"
      fi
      ;;
    3) ;;
    *)
      reason="$(head -n 1 "$err_file" 2>/dev/null | tr -c '[:print:]' ' ')"
      log_failure "${reason:-wrap failed (awk exit $rc)}"
      ;;
  esac
  [[ "$err_file" == /dev/null ]] || rm -f "$err_file"
  return 0
}

main
exit 0
