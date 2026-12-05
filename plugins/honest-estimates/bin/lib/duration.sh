#!/usr/bin/env bash

# Durations for the `est` CLI. Everything is stored in whole minutes; a day is
# 1440, a week 10080 and a month 43200 (30 days) calendar minutes.

# awk functions shared by every awk program that prints durations. fmt(m)
# prints minutes for people; range(lo, hi) prints "lo to hi" or one value.
# shellcheck disable=SC2034  # reason: read by the awk calls in the other lib files
EST_AWK_FMT='
function est_num(x) { return int(x * 10 + 0.5) / 10 }
function est_unit(m) {
  if (m < 10080) return 1440
  if (m < 131040) return 10080
  return 43200
}
function est_in(m, u) { return est_num(m / u) (u == 1440 ? " d" : (u == 10080 ? " w" : " mo")) }
function fmt(m,  h, r) {
  if (m < 60) return m " min"
  if (m < 1440) { h = int(m / 60); r = m - h * 60; return r ? h " h " r " m" : h " h" }
  return est_in(m, est_unit(m))
}
function range(lo, hi,  u) {
  if (lo == hi) return fmt(lo)
  if (hi >= 1440) { u = est_unit(hi); if (lo >= u) return est_in(lo, u) " to " est_in(hi, u) }
  return fmt(lo) " to " fmt(hi)
}
'

# Print one duration ("45min", "2 h", "1.5d", "3 weeks", "2mo") in minutes.
# Returns 1 when it is not a duration.
est_dur_parse() {
  local out
  out="$(printf '%s\n' "$1" | LC_ALL=C awk '
    NR == 1 {
      s = tolower($0); gsub(/[ \t]/, "", s)
      if (!match(s, /^[0-9]+(\.[0-9]+)?/)) exit 1
      n = substr(s, 1, RLENGTH) + 0; u = substr(s, RLENGTH + 1)
      if (u ~ /^(m|min|mins|minute|minutes)$/) f = 1
      else if (u ~ /^(h|hr|hrs|hour|hours)$/) f = 60
      else if (u ~ /^(d|day|days)$/) f = 1440
      else if (u ~ /^(w|wk|wks|week|weeks)$/) f = 10080
      else if (u ~ /^(mo|month|months)$/) f = 43200
      else exit 1
      m = int(n * f + 0.5)
      if (m < 1) exit 1
      print m
    }')" || return 1
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}

# Print a range ("1-2h", "1h-2h", "2–3 weeks", "3d") as "low high" minutes.
# A low end with no unit takes the high end's unit. Returns 1 when it is not
# a range or low is above high.
est_range_parse() {
  local text lo hi lo_m hi_m
  text="$(printf '%s\n' "$1" | sed 's/–/-/g')"
  case "$text" in
    *-*)
      lo="${text%%-*}"
      hi="${text#*-}"
      lo="$(printf '%s' "$lo" | tr -d ' ')"
      case "$lo" in
        *[!0-9.]*) ;;
        *) lo="$lo$(printf '%s' "$hi" | tr -d ' ' | sed 's/^[0-9.]*//')" ;;
      esac
      ;;
    *)
      lo="$text"
      hi="$text"
      ;;
  esac
  lo_m="$(est_dur_parse "$lo")" || return 1
  hi_m="$(est_dur_parse "$hi")" || return 1
  [ "$lo_m" -le "$hi_m" ] || return 1
  printf '%s %s\n' "$lo_m" "$hi_m"
}
