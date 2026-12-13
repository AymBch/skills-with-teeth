#!/usr/bin/env bash

# Reader for the Claude Code transcript (JSONL, one entry per line). Sourced by
# bin/hw. No jq (ADR 0004): entries are read with bash patterns. Anything the
# reader does not recognise leaves its outputs empty, never an error.
#
# Entry shapes read:
#   user prompt   {"type":"user","message":{"role":"user","content":"text"}}
#                 or content as an array holding {"type":"text","text":"..."}
#   tool call     {"type":"assistant","message":{"content":[{"type":"tool_use",
#                 "id":"..","name":"Bash","input":{...}}]}}
#   tool result   {"type":"user","message":{"content":[{"type":"tool_result",
#                 "tool_use_id":"..","content":"..."}]}}  (not a user prompt)

# hw_tr_unescape <json string body>: undo the common JSON escapes into
# HW_TR_TEXT.
hw_tr_unescape() {
  local s="$1"
  s="${s//\\\\/$'\x01'}"
  s="${s//\\\"/\"}"
  s="${s//\\n/ }"
  s="${s//\\t/ }"
  s="${s//\\r/ }"
  s="${s//\\\//\/}"
  HW_TR_TEXT="${s//$'\x01'/\\}"
}

# hw_tr_prompt_of <entry line>: sets HW_TR_IS_PROMPT to 1 and HW_TR_TEXT to the
# prompt text when the entry is a real user prompt; a tool_result entry is not
# one. Otherwise HW_TR_IS_PROMPT is 0.
hw_tr_prompt_of() {
  local line="$1" re_str re_txt
  re_str='"content":"(([^"\\]|\\.)*)"'
  re_txt='"type":"text","text":"(([^"\\]|\\.)*)"'
  HW_TR_IS_PROMPT=0
  HW_TR_TEXT=""
  case "$line" in
    *'"type":"user"'*) ;;
    *) return 0 ;;
  esac
  case "$line" in
    *'"type":"tool_result"'*) return 0 ;;
  esac
  if [[ "$line" =~ $re_txt ]]; then
    HW_TR_IS_PROMPT=1
    hw_tr_unescape "${BASH_REMATCH[1]}"
  elif [[ "$line" =~ $re_str ]]; then
    HW_TR_IS_PROMPT=1
    hw_tr_unescape "${BASH_REMATCH[1]}"
  fi
}

# hw_tr_read <path>: fill HW_TR_PROMPT (last user prompt text), HW_TR_TOOLS
# (this turn's tool names, one per line), HW_TR_INPUTS (this turn's tool_use
# entries, raw, one per line) and HW_TR_RESULTS (this turn's tool_result
# entries, raw, one per line). This turn is everything after the last prompt.
# HW_TR_ALL_TOOLS and HW_TR_ALL_RESULTS hold the same for the whole session.
hw_tr_read() {
  local path="$1" line name rest
  local re_use='"type":"tool_use","id":"[^"]*","name":"([^"]*)"(.*)'
  HW_TR_PROMPT=""
  HW_TR_TOOLS=""
  HW_TR_INPUTS=""
  HW_TR_RESULTS=""
  HW_TR_ALL_TOOLS=""
  HW_TR_ALL_RESULTS=""
  { [ -n "$path" ] && [ -f "$path" ] && [ -r "$path" ]; } || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    hw_tr_prompt_of "$line"
    if [ "$HW_TR_IS_PROMPT" -eq 1 ]; then
      HW_TR_PROMPT="$HW_TR_TEXT"
      HW_TR_TOOLS=""
      HW_TR_INPUTS=""
      HW_TR_RESULTS=""
      continue
    fi
    case "$line" in
      *'"type":"tool_result"'*)
        HW_TR_RESULTS="${HW_TR_RESULTS:+$HW_TR_RESULTS$'\n'}$line"
        HW_TR_ALL_RESULTS="${HW_TR_ALL_RESULTS:+$HW_TR_ALL_RESULTS$'\n'}$line"
        ;;
      *'"type":"tool_use"'*)
        HW_TR_INPUTS="${HW_TR_INPUTS:+$HW_TR_INPUTS$'\n'}$line"
        rest="$line"
        while [[ "$rest" =~ $re_use ]]; do
          name="${BASH_REMATCH[1]}"
          rest="${BASH_REMATCH[2]}"
          HW_TR_TOOLS="${HW_TR_TOOLS:+$HW_TR_TOOLS$'\n'}$name"
          HW_TR_ALL_TOOLS="${HW_TR_ALL_TOOLS:+$HW_TR_ALL_TOOLS$'\n'}$name"
        done
        ;;
    esac
  done <"$path" 2>/dev/null
  return 0
}

# hw_tr_exempt_trigger: print the first exemption trigger found in the last
# user prompt (case-insensitive), or nothing. Call hw_tr_read first.
hw_tr_exempt_trigger() {
  local lower t
  lower="$(printf '%s' "$HW_TR_PROMPT" | tr '[:upper:]' '[:lower:]')"
  lower="$(printf '%s' "$lower" | sed "s/’/'/g")"
  for t in "how do I" "how can I" "what's the command" "steps to" "walk me through" \
    "show me how" "give me the command" "I'll run it" "let me run" "don't run"; do
    case "$lower" in
      *"$(printf '%s' "$t" | tr '[:upper:]' '[:lower:]')"*)
        printf '%s' "$t"
        return 0
        ;;
    esac
  done
  return 0
}

# hw_tr_gui_used: succeeds when a browser or GUI tool was used this session
# (tool name matching browser, chrome, computer, playwright, screenshot).
hw_tr_gui_used() {
  local lower
  lower="$(printf '%s' "$HW_TR_ALL_TOOLS" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *browser* | *chrome* | *computer* | *playwright* | *screenshot*) return 0 ;;
  esac
  return 1
}

# hw_tr_result_has <text>: succeeds when the text appears, case-insensitively,
# in a tool result anywhere in the session.
hw_tr_result_has() {
  [ -n "$1" ] || return 1
  printf '%s' "$HW_TR_ALL_RESULTS" | grep -qiF -- "$1"
}
