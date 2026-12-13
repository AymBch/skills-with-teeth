#!/usr/bin/env bash

# Handoff log row writer for the no-homework `hw` CLI. Sourced by bin/hw.

# Print the date (YYYY-MM-DD, UTC) of an epoch second; BSD and GNU date differ.
hw_log_date() {
  date -u -r "$1" +%Y-%m-%d 2>/dev/null || date -u -d "@$1" +%Y-%m-%d
}

# Make a value safe for one TSV field: tabs and newlines become spaces and the
# text is cut to $2 characters (default: no cut).
hw_log_field() {
  local v="$1" max="${2:-0}"
  v="${v//$'\t'/ }"
  v="${v//$'\n'/ }"
  v="${v//$'\r'/ }"
  if [ "$max" -gt 0 ]; then
    v="${v:0:$max}"
  fi
  printf '%s' "$v"
}

# Append one Handoff log row: status, reason, pattern label, trigger phrase.
# The date comes from hw_now and the project is the basename of the cwd.
hw_log_row() {
  local status="$1" reason="${2:-}" label="${3:-}" trigger="${4:-}"
  local file dir
  file="$(hw_log_path)"
  dir="$(dirname "$file")"
  local row
  row="$(printf '%s\t%s\t%s\t%s\t%s\t%s' \
    "$(hw_log_date "$(hw_now)")" \
    "$(hw_log_field "$(basename "$PWD")")" \
    "$status" \
    "$(hw_log_field "$reason")" \
    "$(hw_log_field "$label")" \
    "$(hw_log_field "$trigger" 80)")"
  if ! { mkdir -p "$dir" && printf '%s\n' "$row" >>"$file"; } 2>/dev/null; then
    hw_log_error "cannot write the Handoff log"
    return 1
  fi
}

# Record an error for the next `hw report`: date and message in the errors
# file. Never fails and never prints: if even this cannot be written, drop it.
hw_log_error() {
  local file
  file="$(hw_errors_path)"
  {
    mkdir -p "$(dirname "$file")" &&
      printf '%s\t%s\n' "$(hw_log_date "$(hw_now)")" "$(hw_log_field "$1" 200)" >>"$file"
  } 2>/dev/null || true
  return 0
}

# The turn tally (per session): one line per event of the turn in progress,
# "blocked" or "handed<TAB><reason>". A turn ends at a pass that is not a
# block, which prints the end-of-turn line and empties the tally.
hw_turn_file() {
  local s
  s="$(printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_')"
  printf '%s/turns/%s\n' "$(hw_state_dir)" "$s"
}

# hw_turn_add <session> <blocked|handed> [reason]: add one event. Never fails.
hw_turn_add() {
  local file
  file="$(hw_turn_file "$1")"
  {
    mkdir -p "$(dirname "$file")" &&
      printf '%s\t%s\n' "$2" "$(hw_log_field "${3:-}")" >>"$file"
  } 2>/dev/null || hw_log_error "cannot write the turn tally"
  return 0
}

# hw_turn_finish <session>: print "Handed to you: N (reasons). Blocked: N."
# when the turn had a handoff or a block, then empty the tally. Reasons are
# listed only when N > 0. Prints nothing on a clean turn. Never fails.
hw_turn_finish() {
  local file
  file="$(hw_turn_file "$1")"
  [ -s "$file" ] || return 0
  awk -F'\t' '
    $1 == "blocked" { b++ }
    $1 == "handed" { h++; if (!($2 in seen)) { seen[$2] = 1; list = list (list == "" ? "" : ", ") $2 } }
    END {
      printf "Handed to you: %d", h
      if (h > 0) printf " (%s)", list
      printf ". Blocked: %d.\n", b
    }' "$file" 2>/dev/null || true
  : >"$file" 2>/dev/null || true
  return 0
}
