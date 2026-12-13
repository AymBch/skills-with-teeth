#!/usr/bin/env bash

# Daily roll-up of old Handoff log rows. Sourced by bin/hw.
#
# Raw rows are kept for 30 days. Older rows (date before the first day of the
# 30-day window) move into daily.tsv as one line per date, project, status and
# reason: date, project, status, reason, count. `hw report` reads both files,
# so its rates do not change when rows roll.

# Print the first date (YYYY-MM-DD) inside an N-day window ending now.
hw_window_start() {
  hw_log_date $(($(hw_now) - $1 * 86400))
}

# Roll old rows into daily.tsv when the last roll-up is more than a day old.
# Never fails: any problem is recorded with hw_log_error and the reply passes.
hw_rollup_maybe() {
  local log stamp now last cutoff keep daily bad
  log="$(hw_log_path)"
  stamp="$(hw_rollup_stamp_path)"
  [ -f "$log" ] || return 0
  now="$(hw_now)"
  last="$(cat "$stamp" 2>/dev/null)" || last=""
  case "$last" in
    '' | *[!0-9]*) last=0 ;;
  esac
  [ $((now - last)) -gt 86400 ] || return 0
  cutoff="$(hw_window_start 30)"
  keep="$log.keep.$$"
  daily="$log.daily.$$"
  # Recent and unreadable rows stay raw; old rows become daily count lines.
  # awk prints the number of unreadable rows.
  if ! bad="$(awk -F'\t' -v cutoff="$cutoff" -v keep="$keep" -v daily="$daily" -v OFS='\t' '
    BEGIN { printf "" > keep; printf "" > daily }
    NF != 6 || $1 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ {
      print > keep; bad++; next
    }
    $1 < cutoff { n[$1 OFS $2 OFS $3 OFS $4]++; next }
    { print > keep }
    END {
      for (k in n) print k, n[k] > daily
      print bad + 0
    }
  ' "$log" 2>/dev/null)"; then
    rm -f "$keep" "$daily"
    hw_log_error "cannot read the Handoff log for the roll-up"
    return 0
  fi
  case "$bad" in
    '' | *[!0-9]*) bad=0 ;;
  esac
  if [ "$bad" -gt 0 ]; then
    hw_log_error "$bad unreadable rows in the Handoff log; the roll-up kept them"
  fi
  if [ -s "$daily" ] && ! cat "$daily" >>"$(hw_daily_path)" 2>/dev/null; then
    rm -f "$keep" "$daily"
    hw_log_error "cannot write the daily roll-up"
    return 0
  fi
  if mv "$keep" "$log" 2>/dev/null; then
    printf '%s\n' "$now" >"$stamp" 2>/dev/null || hw_log_error "cannot write the roll-up stamp"
  else
    hw_log_error "cannot replace the Handoff log after the roll-up"
  fi
  rm -f "$keep" "$daily"
  return 0
}
