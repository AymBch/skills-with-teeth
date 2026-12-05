#!/usr/bin/env bash

# `est report`: the Track record and its hit rate, or with --quiet the lines
# for the end-of-turn report: tasks closed since the last one and failures
# that were let through (ADR 0007).
#
# failures.tsv: epoch, text. Written by `est fail`, cleared once shown.

est_failures_path() { printf '%s\n' "$(est_state_dir)/failures.tsv"; }

# est fail <text>: log a failure that was let through. Hooks only.
est_fail() {
  local text
  text="$(printf '%s' "$*" | tr '\t\n' '  ')"
  [ -n "$text" ] || est_usage
  est_state_init
  printf '%s\t%s\n' "$(est_now)" "$text" >> "$(est_failures_path)"
}

est_report_quiet() {
  local dir project pending failures
  dir="$(est_state_dir)"
  [ -d "$dir" ] || return 0
  project="$(est_project)"
  pending="$(est_pending_path)"
  failures="$(est_failures_path)"
  est_lock
  if [ -s "$pending" ]; then
    LC_ALL=C awk -F '\t' -v p="$project" "$EST_AWK_FMT"'
      $1 == p {
        miss = ($6 < $4 || $6 > $5)
        printf "honest-estimates: %s%s: estimated %s, took %s%s\n", miss ? "miss: " : "", $2,
          range($4, $5), fmt($6), miss ? "" : ", in range"
      }' "$pending"
    est_drop_project "$pending" 1 "$project"
  fi
  if [ -s "$failures" ]; then
    LC_ALL=C awk -F '\t' '{ n++; last = $2 }
      END { if (n == 1) print "honest-estimates: failed open: " last
            else if (n > 1) print "honest-estimates: failed open " n " times, last: " last }' "$failures"
    : > "$failures"
  fi
  est_unlock
}

est_report() {
  if [ "${1:-}" = --quiet ]; then
    est_report_quiet
    return
  fi
  [ "$#" -eq 0 ] || est_usage
  est_state_init
  printf 'Track record: %s\n' "$(est_record_path)"
  grep -v '^#' "$(est_record_path)" | LC_ALL=C awk -F '\t' "$EST_AWK_FMT"'
    {
      verdict = "-"; actual = "-"
      if ($11 == "done" && $8 != "-") {
        actual = fmt($8); done++
        if ($8 >= $6 && $8 <= $7) { verdict = "in range"; hit++ } else verdict = "miss"
      }
      printf "%-5s %-6s %-20s %-20s %-10s %-9s %s  %s\n", $11, $4, $3, range($6, $7), actual, verdict, $9, $2
    }
    END {
      if (done) printf "Hit rate: %d of %d done tasks in range (%d%%)\n", hit, done, int(hit * 100 / done + 0.5)
      else print "Hit rate: no done tasks yet"
    }'
  if [ -s "$(est_active_path)" ]; then
    LC_ALL=C awk -F '\t' '{ printf "Active: %s (%s)\n", $2, $1 }' "$(est_active_path)"
  fi
}
