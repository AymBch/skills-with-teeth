#!/usr/bin/env bash

# Detector for the no-homework `hw` CLI. Sourced by bin/hw.
#
# hw_detect <reply> sets, for the whole reply:
#   HW_DET_STATUS   blocked | clean
#   HW_DET_LABEL    pattern label ("" when clean)
#   HW_DET_TRIGGER  the offending line ("" when clean)
# Tickets 03 and 06 extend this file only.

# Lines that are never a Handoff, whatever they contain.
hw_detect_never() {
  local l="$1"
  case "$l" in
    *"you can run"* | *"to do this, run"*) return 0 ;;
  esac
  case "$l" in
    *\?)
      case "$l" in
        "which "* | "what "* | "should "* | "do you "* | "would you prefer"*) return 0 ;;
      esac
      ;;
  esac
  return 1
}

# True when the line holds an inline `command`.
hw_detect_inline() {
  [[ "$1" =~ \`[^\`]+\` ]]
}

# True when a line holds a concrete command: inline here, or inline or a fenced
# block on the next line.
hw_detect_concrete() {
  local l="$1" next="${2:-}"
  hw_detect_inline "$l" && return 0
  case "$next" in
    '```'* | '~~~'*) return 0 ;;
  esac
  hw_detect_inline "$next"
}

# shellcheck disable=SC2034 # HW_DET_* are the result, read by check.sh
hw_detect() {
  local reply="$1"
  local -a lines
  local i=0 n=0 line lower trimmed next fence=0
  HW_DET_STATUS="clean"
  HW_DET_LABEL=""
  HW_DET_TRIGGER=""
  while IFS= read -r line || [ -n "$line" ]; do
    lines[n]="$line"
    n=$((n + 1))
  done <<<"$reply"
  while [ "$i" -lt "$n" ]; do
    line="${lines[i]}"
    next="${lines[i + 1]:-}"
    i=$((i + 1))
    trimmed="${line#"${line%%[![:space:]]*}"}"
    case "$trimmed" in
      '```'* | '~~~'*)
        fence=$((1 - fence))
        continue
        ;;
    esac
    [ "$fence" -eq 0 ] || continue
    hw_tag_line "$line" && continue
    lower="$(printf '%s' "$trimmed" | tr '[:upper:]' '[:lower:]')"
    hw_detect_never "$lower" && continue
    local label=""
    if [[ "$lower" =~ run[[:space:]].*[[:space:]]and[[:space:]](tell|let)[[:space:]]me ]]; then
      label="run-and-tell"
    else
      case "$lower" in
        *"please run"* | *"now run"* | *"restart the"*) label="shell-handoff" ;;
      esac
    fi
    [ -n "$label" ] || continue
    hw_detect_concrete "$trimmed" "${next#"${next%%[![:space:]]*}"}" || continue
    HW_DET_STATUS="blocked"
    HW_DET_LABEL="$label"
    HW_DET_TRIGGER="$trimmed"
    return 0
  done
  return 0
}
