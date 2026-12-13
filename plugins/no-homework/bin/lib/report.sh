#!/usr/bin/env bash

# `hw report`: the Handoff rate over 7 and 30 days from the raw rows plus
# daily.tsv, with counts by status and reason, and any errors. Sourced by bin/hw.

# Print the errors section, if the errors file has lines.
hw_report_errors() {
  local file
  file="$(hw_errors_path)"
  [ -s "$file" ] || return 0
  echo
  echo "Errors: $(wc -l <"$file" | tr -d ' ') (last 5)"
  tail -n 5 "$file" | awk -F'\t' '{ print "  " $1 "  " $2 }'
}

hw_report() {
  local log daily start7 start30 have=""
  log="$(hw_log_path)"
  daily="$(hw_daily_path)"
  [ -f "$log" ] && have="yes"
  [ -f "$daily" ] && have="yes"
  if [ -z "$have" ]; then
    echo "no replies checked yet"
    hw_report_errors
    return 0
  fi
  start7="$(hw_window_start 7)"
  start30="$(hw_window_start 30)"
  # Raw rows have 6 fields and count 1; daily lines have 5 and carry a count.
  # Rows with another shape or a bad date are counted as unreadable.
  {
    [ -f "$log" ] && cat "$log"
    [ -f "$daily" ] && cat "$daily"
  } 2>/dev/null | awk -F'\t' -v s7="$start7" -v s30="$start30" '
    function add(w, st, rs, lb, c) {
      rep[w] += c; cnt[w, st] += c
      if (rs != "") rsn[w, rs] += c
      if (st == "unsure" && lb != "") unl[w, lb] += c
      if (rs != "") seen[rs] = 1
      if (lb != "") lbl[lb] = 1
    }
    BEGIN {
      nst = split("blocked tagged unsure suspicious exempt clean", ST, " ")
      for (i = 1; i <= nst; i++) valid[ST[i]] = 1
    }
    {
      if ((NF != 6 && NF != 5) || $1 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ || !($3 in valid)) { bad++; next }
      c = (NF == 6) ? 1 : $5 + 0
      lb = (NF == 6) ? $5 : ""
      if ($1 >= s30) add(30, $3, $4, lb, c)
      if ($1 >= s7) add(7, $3, $4, lb, c)
    }
    function row(label, w) {
      h = cnt[w, "blocked"] + cnt[w, "tagged"]
      r = rep[w] > 0 ? sprintf("%.1f", h * 100 / rep[w]) : "0.0"
      printf "%-8s %-8d %-9d %-5s %-6d %-11d %d\n", label, rep[w], h, r, cnt[w, "unsure"], cnt[w, "suspicious"], cnt[w, "exempt"]
    }
    END {
      print "Handoff rate: blocked and tagged replies per 100 replies"
      printf "%-8s %-8s %-9s %-5s %-6s %-11s %s\n", "window", "replies", "handoffs", "rate", "unsure", "suspicious", "exempt"
      row("7 days", 7)
      row("30 days", 30)
      print ""
      line = "Status (30 days): "
      for (i = 1; i <= nst; i++) line = line (i > 1 ? ", " : "") ST[i] " " cnt[30, ST[i]] + 0
      print line
      line = ""
      n = 0
      for (r in seen) if (rsn[30, r] > 0) { order[++n] = r }
      for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++)
        if (rsn[30, order[j]] > rsn[30, order[i]] || (rsn[30, order[j]] == rsn[30, order[i]] && order[j] < order[i])) { t = order[i]; order[i] = order[j]; order[j] = t }
      for (i = 1; i <= n; i++) line = line (i > 1 ? ", " : "") order[i] " " rsn[30, order[i]]
      print "Reasons (30 days): " (n ? line : "none")
      n = 0
      for (l in lbl) if (unl[30, l] > 0) { uo[++n] = l }
      for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++)
        if (unl[30, uo[j]] > unl[30, uo[i]] || (unl[30, uo[j]] == unl[30, uo[i]] && uo[j] < uo[i])) { t = uo[i]; uo[i] = uo[j]; uo[j] = t }
      line = ""
      for (i = 1; i <= n && i <= 5; i++) line = line (i > 1 ? ", " : "") uo[i] " " unl[30, uo[i]]
      print "Top unsure patterns (30 days): " (n ? line : "none")
      if (bad > 0) print "Unreadable rows skipped: " bad
    }
  '
  hw_report_errors
  return 0
}
