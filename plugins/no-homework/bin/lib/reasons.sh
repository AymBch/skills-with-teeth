#!/usr/bin/env bash

# Tag parser and reason gate for the no-homework `hw` CLI. Sourced by bin/hw.
# The per-reason checks land in ticket 04, in this file only.

HW_REASONS="needs-approval needs-credentials no-access your-choice"

# hw_tag_line <line>: succeeds when the line is a tag line with one of the four
# reasons, and sets HW_TAG_REASON. A tag with another reason counts as no tag.
# A tag line starts, after indentation or a list marker, with `[you · reason]`.
# shellcheck disable=SC2034 # HW_TAG_REASON is the result, read by check.sh
hw_tag_line() {
  local re='^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*\[you · ([a-z-]+)\]'
  local r
  HW_TAG_REASON=""
  [[ "$1" =~ $re ]] || return 1
  for r in $HW_REASONS; do
    if [ "${BASH_REMATCH[2]}" = "$r" ]; then
      HW_TAG_REASON="$r"
      return 0
    fi
  done
  return 1
}
