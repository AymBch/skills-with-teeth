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
  mkdir -p "$dir" || return 1
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(hw_log_date "$(hw_now)")" \
    "$(hw_log_field "$(basename "$PWD")")" \
    "$status" \
    "$(hw_log_field "$reason")" \
    "$(hw_log_field "$label")" \
    "$(hw_log_field "$trigger" 80)" >>"$file"
}
