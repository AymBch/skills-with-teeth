#!/usr/bin/env bash

# Tag parser and reason gate for the no-homework `hw` CLI. Sourced by bin/hw.
# The per-reason checks are in hw_reason_check.

HW_REASONS="needs-approval needs-credentials no-access your-choice"

# hw_tag_line <line>: succeeds when the line is a tag line with one of the four
# reasons, and sets HW_TAG_REASON. A tag with another reason counts as no tag.
# A tag line starts, after indentation or a list marker, with `[you · reason]`;
# `[you - reason]` and `[you: reason]` count as the same tag.
# shellcheck disable=SC2034 # HW_TAG_REASON is the result, read by check.sh
hw_tag_line() {
  local re='^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*\[you( · | - |: )([a-z-]+)\]'
  local r
  HW_TAG_REASON=""
  [[ "$1" =~ $re ]] || return 1
  for r in $HW_REASONS; do
    if [ "${BASH_REMATCH[3]}" = "$r" ]; then
      HW_TAG_REASON="$r"
      return 0
    fi
  done
  return 1
}

# hw_tag_unknown_line <line>: succeeds when the line is shaped like a tag line
# but its reason is not one of the four. That counts as no reason (ADR 0019).
hw_tag_unknown_line() {
  local re='^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*\[you([[:space:]]*·|[[:space:]]+-|:)[^]]*\]'
  [[ "$1" =~ $re ]] && ! hw_tag_line "$1"
}

# hw_reason_check <reason> <line> [fenced] [full]: run the check for the tag's reason
# on the tag line, and set HW_RC_STATUS to tagged, suspicious or noreason.
# `fenced` is "fenced" when a fenced block follows the line. `full` is "full"
# when a transcript was read: a no-access quote must then appear in a tool
# result, else it is suspicious. ADR 0019.
# shellcheck disable=SC2034 # HW_RC_STATUS is the result, read by check.sh
hw_reason_check() {
  local reason="$1" line="$2" fenced="${3:-}" full="${4:-}" low step quote
  # shellcheck disable=SC2016 # backticks are literal regex characters
  local quoted='(fails|failed|error).*(`[^`]+`|"[^"]+")'
  low="$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]')"
  step="$(printf '%s' "$low" | sed -E 's/^[^]]*\][[:space:]]*//')"
  HW_RC_STATUS="suspicious"
  case "$reason" in
    needs-approval)
      printf '%s\n' "$low" | grep -Eq '(deploy|push|publish|delete|drop|migrate|send|pay|merge to main|force|production)' && HW_RC_STATUS="tagged"
      ;;
    needs-credentials)
      printf '%s\n' "$low" | grep -Eq '(password|token|api key|login|sign-in|2fa|otp)' && HW_RC_STATUS="tagged"
      ;;
    no-access)
      HW_RC_STATUS="noreason"
      if printf '%s\n' "$low" | grep -Eq '(fails|failed|error)[^:`"]*:[[:space:]]*[^[:space:]]' ||
        [[ "$low" =~ $quoted ]]; then
        HW_RC_STATUS="tagged"
        if [ "$full" = "full" ]; then
          quote="$(hw_reason_quote "$step")"
          hw_tr_result_has "$quote" || HW_RC_STATUS="suspicious"
        fi
      fi
      ;;
    your-choice)
      HW_RC_STATUS="tagged"
      if [ -n "$fenced" ] || [[ "$step" == *'```'* ]] || [[ "$step" == '`'* ]] ||
        [[ "$step" == '$ '* ]] ||
        printf '%s\n' "$step" | grep -Eq '^(npm|npx|git|make|brew|sudo|cd|docker|pip|bash|sh|curl|yarn|cargo|go|flutter|dart) '; then
        HW_RC_STATUS="suspicious"
      fi
      ;;
  esac
}

# hw_reason_quote <lowercased step>: print the quoted error: the text after the
# colon, else the first backtick or double-quoted text.
hw_reason_quote() {
  local s="$1" re_colon='(fails|failed|error)[^:`"]*:[[:space:]]*(.*[^[:space:]])'
  local bt='`' re_q
  re_q="($bt([^$bt]+)$bt|\"([^\"]+)\")"
  if [[ "$s" =~ $re_colon ]]; then
    printf '%s' "${BASH_REMATCH[2]}"
  elif [[ "$s" =~ $re_q ]]; then
    printf '%s' "${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
  fi
}
