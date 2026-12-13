#!/usr/bin/env bash

# `hw check`: read a final reply on stdin, block a Handoff, write one log row.
# Sourced by bin/hw.

hw_check_message() {
  cat <<MSG
This reply hands a step to the user:

  $1

Fix it one of two ways:
  1. Run it yourself with your own tools, then report the result.
  2. If only the user can do it, tag the line with one of four reasons:
     [you · <reason>] step
     needs-approval, needs-credentials, no-access (quote the error), your-choice
MSG
}

hw_check() {
  local host="" session="" transcript=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --host | --session | --transcript)
        [ "$#" -ge 2 ] || hw_usage
        case "$1" in
          --host) host="$2" ;;
          --session) session="$2" ;;
          --transcript) transcript="$2" ;;
        esac
        shift 2
        ;;
      *) hw_usage ;;
    esac
  done
  # Host and session are read by later tickets; none needed yet.
  : "$host" "$session"
  local full=""
  [ -n "$transcript" ] && [ -f "$transcript" ] && full="full"

  local reply line tagged_reason="" tagged_line=""
  reply="$(cat)"
  hw_detect "$reply" "$full"
  if [ "$HW_DET_STATUS" = "blocked" ]; then
    hw_log_row blocked "" "$HW_DET_LABEL" "$HW_DET_TRIGGER" || true
    hw_check_message "$HW_DET_TRIGGER"
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    if hw_tag_line "$line"; then
      tagged_reason="$HW_TAG_REASON"
      tagged_line="$line"
      break
    fi
  done <<<"$reply"
  if [ -n "$tagged_reason" ]; then
    hw_log_row tagged "$tagged_reason" "" "$tagged_line" || true
  elif [ "$HW_DET_STATUS" = "unsure" ]; then
    hw_log_row unsure "" "$HW_DET_LABEL" "$HW_DET_TRIGGER" || true
  else
    hw_log_row clean || true
  fi
  return 0
}
