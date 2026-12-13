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

# hw_check_rank <status>: 3 no reason, 2 suspicious, 1 tagged, 0 none.
hw_check_rank() {
  case "$1" in
    noreason) echo 3 ;;
    suspicious) echo 2 ;;
    tagged) echo 1 ;;
    *) echo 0 ;;
  esac
}

# hw_check_merge <reason> <line>: keep the worst HW_RC_STATUS seen so far in
# worst, with its reason and line in tagged_reason, tagged_line (the caller's
# locals). Worst wins: blocked over suspicious over tagged.
hw_check_merge() {
  if [ "$(hw_check_rank "$HW_RC_STATUS")" -gt "$(hw_check_rank "$worst")" ]; then
    worst="$HW_RC_STATUS"
    tagged_reason="$1"
    tagged_line="$2"
  fi
}

hw_check_noreason() {
  cat <<MSG
This reply tags a step with no reason:

  $1

The no-access tag counts as no reason until it quotes the error from a real
attempt. Run the step yourself and quote what failed, for example:
  [you · no-access] npm install fails here: EACCES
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
  local full="" gui=""
  [ -n "$transcript" ] && [ -f "$transcript" ] && full="full"

  local reply line tagged_reason="" tagged_line="" pending="" pending_reason="" worst=""
  reply="$(cat)"
  if [ -n "$full" ]; then
    local exempt_by
    hw_tr_read "$transcript"
    exempt_by="$(hw_tr_exempt_trigger)"
    if [ -n "$exempt_by" ]; then
      hw_log_row exempt "" "" "$exempt_by" || true
      return 0
    fi
  fi
  [ -n "$full" ] && hw_tr_gui_used && gui="gui"
  hw_detect "$reply" "$full" "$gui"
  local al_written="" al_hit=""
  [ -n "$full" ] && hw_al_written_this_turn && al_written="yes"
  if [ "$HW_DET_STATUS" = "blocked" ] && [ -z "$al_written" ]; then
    al_hit="$(hw_al_match "$HW_DET_TRIGGER")" || al_hit=""
    if [ -n "$al_hit" ]; then
      hw_log_row exempt "" "" "$al_hit" || true
      return 0
    fi
  fi
  if [ "$HW_DET_STATUS" = "blocked" ]; then
    hw_log_row blocked "" "$HW_DET_LABEL" "$HW_DET_TRIGGER" || true
    hw_check_message "$HW_DET_TRIGGER"
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$pending" ]; then
      case "$line" in
        *\`\`\`*) hw_reason_check "$pending_reason" "$pending" fenced "$full" ;;
        *) hw_reason_check "$pending_reason" "$pending" "" "$full" ;;
      esac
      hw_check_merge "$pending_reason" "$pending"
      pending=""
    fi
    if hw_tag_line "$line"; then
      pending="$line"
      pending_reason="$HW_TAG_REASON"
    fi
  done <<<"$reply"
  if [ -n "$pending" ]; then
    hw_reason_check "$pending_reason" "$pending" "" "$full"
    hw_check_merge "$pending_reason" "$pending"
  fi
  if [ "$worst" = "noreason" ]; then
    hw_log_row blocked "$tagged_reason" "" "$tagged_line" || true
    hw_check_noreason "$tagged_line"
    return 1
  elif [ -n "$worst" ]; then
    hw_log_row "$worst" "$tagged_reason" "" "$tagged_line" || true
  elif [ -n "$al_written" ]; then
    hw_log_row suspicious "" "$HW_DET_LABEL" "allowlist written this turn" || true
  elif [ "$HW_DET_STATUS" = "unsure" ]; then
    hw_log_row unsure "" "$HW_DET_LABEL" "$HW_DET_TRIGGER" || true
  else
    hw_log_row clean || true
  fi
  return 0
}
