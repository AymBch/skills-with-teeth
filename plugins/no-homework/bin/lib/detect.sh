#!/usr/bin/env bash

# Detector for the no-homework `hw` CLI. Sourced by bin/hw.
#
# hw_detect <reply> sets, for the whole reply:
#   HW_DET_STATUS   blocked | unsure | clean
#   HW_DET_LABEL    pattern label ("" when clean)
#   HW_DET_TRIGGER  the offending line ("" when clean)
# A second argument "full" (a transcript is present) adds the wider shell-handoff
# phrases. A third argument "gui" (the transcript shows a browser or GUI tool used
# this session) makes a gui-step line blocked, not unsure (ADR 0018). A blocked line wins over an unsure one anywhere in the reply.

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

# True when a lowercased line is a numbered item that hands a command over:
# "1. Now run `x`", "2) then run `y` and paste the output".
hw_detect_next_step() {
  [[ "$1" =~ ^[0-9]+[.\)][[:space:]]+((now|then|next|first|finally|also)[[:space:]]+)?(run|restart|paste|execute)[[:space:]] ]]
}

# Print an unsure label for a lowercased line with no concrete command, or
# nothing.
hw_detect_unsure() {
  local l="$1"
  case "$l" in
    *"let me know if it works"* | *"test it and tell me"*)
      printf 'verify-handoff'
      return 0
      ;;
  esac
  case "$l" in
    *"want me to run"*"?")
      printf 'permission-ask'
      return 0
      ;;
  esac
  case " $l " in
    *"go to settings"* | *"open the menu"* | *" click the "* | *" click on "* | *" click "[a-z]*)
      printf 'gui-step'
      return 0
      ;;
  esac
  return 1
}

# shellcheck disable=SC2034 # HW_DET_* are the result, read by check.sh
hw_detect() {
  local reply="$1" full="${2:-}" gui="${3:-}" ulabel="" utrigger=""
  local -a lines
  local i=0 n=0 j line lower trimmed next fence=0
  HW_DET_STATUS="clean"
  HW_DET_LABEL=""
  HW_DET_TRIGGER=""
  hw_split_lines "$reply"
  n="$HW_NLINES"
  for ((j = 0; j < n; j++)); do
    lines[j]="${HW_LINES[j]}"
  done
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
    local label="" u=""
    if [ "$full" = "full" ] && hw_detect_next_step "$lower"; then
      label="next-steps"
    elif [[ "$lower" =~ run[[:space:]].*[[:space:]]and[[:space:]](tell|let)[[:space:]]me ]]; then
      label="run-and-tell"
    elif [ "$full" = "full" ] && { [[ "$lower" == *"paste the output"* ]] || [[ "$lower" == *"let me know what it says"* ]]; }; then
      label="run-and-tell"
    else
      case "$lower" in
        *"please run"* | *"now run"* | *"restart the"*) label="shell-handoff" ;;
      esac
      if [ -z "$label" ] && [ "$full" = "full" ]; then
        case "$lower" in
          *"you'll need to run"* | *"you’ll need to run"* | *"you need to run"* | *"run this"* | *"paste this"*)
            label="shell-handoff"
            ;;
        esac
      fi
    fi
    if [ -z "$label" ]; then
      if [ -z "$ulabel" ] && ! hw_detect_inline "$trimmed" && u="$(hw_detect_unsure "$lower")"; then
        if [ "$u" = "gui-step" ] && [ "$gui" = "gui" ]; then
          HW_DET_STATUS="blocked"
          HW_DET_LABEL="$u"
          HW_DET_TRIGGER="$trimmed"
          return 0
        fi
        ulabel="$u"
        utrigger="$trimmed"
      fi
      continue
    fi
    hw_detect_concrete "$trimmed" "${next#"${next%%[![:space:]]*}"}" || continue
    HW_DET_STATUS="blocked"
    HW_DET_LABEL="$label"
    HW_DET_TRIGGER="$trimmed"
    return 0
  done
  if [ -n "$ulabel" ]; then
    HW_DET_STATUS="unsure"
    HW_DET_LABEL="$ulabel"
    HW_DET_TRIGGER="$utrigger"
  fi
  return 0
}
