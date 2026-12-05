#!/usr/bin/env bash

# `est check`: the estimate rule. A reply breaks it when it puts days, weeks
# or months on an Agent task, or when it gives an effort estimate in those
# units with no `est plan` breakdown. Human and Wait tasks may use any unit
# (ADR 0012). Prints why on stdout and exits 1; exits 0 when the reply is fine.

est_check() {
  LC_ALL=C awk -v marker="$EST_PLAN_MARKER" '
    BEGIN {
      effort = "(^|[^a-z])(take|takes|taking|need|needs|needed|build|building|finish|finishing|estimate|estimated|about|around|roughly)([^a-z]|$)"
      qty = "(^|[^a-z])([0-9]|a few|few|a couple|couple|several|one|two|three|four|five|six|seven|eight|nine|ten)"
      word = "([ -]+[a-z0-9.-]+)?"
      unit = "[ -]+(days?|weeks?|months?)([^a-z]|$)"
      human = qty word word unit
      agent_unit = "[0-9.]+ ?(d|w|mo|days?|weeks?|months?)([^a-z]|$)"
    }
    {
      line = tolower($0)
      gsub("\342\200\223", "-", line)
      if (index($0, marker)) has_plan = 1
      cell = line
      sub(/^[ \t|*`>-]+/, "", cell)
      if (bad_agent == "" && cell ~ /^agent([^a-z]|$)/ && cell ~ agent_unit) bad_agent = $0
      if (bad_prose == "" && line ~ effort && line ~ human) bad_prose = $0
    }
    function quote(s) {
      sub(/^[ \t]+/, "", s)
      return length(s) > 100 ? substr(s, 1, 100) "..." : s
    }
    END {
      if (bad_agent != "") {
        printf "honest-estimates: an Agent task is estimated in days, weeks or months: \"%s\". " \
          "Agents work in minutes and hours. Size Agent tasks S, M or L in est plan; " \
          "only Human and Wait tasks take calendar units.\n", quote(bad_agent)
        exit 1
      }
      if (!has_plan && bad_prose != "") {
        printf "honest-estimates: this estimate uses human-team units with no breakdown: \"%s\". " \
          "Break the work into tasks tagged Agent, Human or Wait, run est plan, " \
          "and give its output instead.\n", quote(bad_prose)
        exit 1
      }
    }'
}
