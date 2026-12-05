#!/usr/bin/env bash

# `est plan`: turn a tagged task list into a breakdown with a range and a
# source on every task, totals per tag, and open entries in the Track record.

# The line `est check` looks for to know a reply carries a breakdown.
EST_PLAN_MARKER='[est plan]'

# Print "low high source" for an Agent task of size S, M or L.
est_agent_range() {
  case "$1" in
    S) printf '15 45 default, not measured\n' ;;
    M) printf '45 120 default, not measured\n' ;;
    L) printf '120 300 default, not measured\n' ;;
  esac
}

est_plan() {
  local line n=0 rows="" name tag third source size lo hi range agent project
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in ''|'#'*) continue ;; esac
    IFS=$'\t' read -r name tag third source <<< "$line"
    [ -n "$name" ] || est_die "line $n: no task name"
    case "$(printf '%s' "$tag" | tr '[:upper:]' '[:lower:]')" in
      agent)
        size="$(printf '%s' "$third" | tr -d ' ' | tr '[:lower:]' '[:upper:]')"
        case "$size" in
          S|M|L) ;;
          *) est_die "line $n: Agent task '$name' needs a size S, M or L" ;;
        esac
        agent="$(est_agent_range "$size")"
        lo="${agent%% *}"
        agent="${agent#* }"
        hi="${agent%% *}"
        source="${agent#* }"
        rows="$rows"$'Agent\t'"$name"$'\t'"$size"$'\t'"$lo"$'\t'"$hi"$'\t'"$source"$'\n'
        ;;
      human|wait)
        tag="$(printf '%s' "$tag" | tr '[:upper:]' '[:lower:]')"
        [ "$tag" = human ] && tag=Human || tag=Wait
        range="$(est_range_parse "$third")" \
          || est_die "line $n: '$third' is not a range (like 2h-4h or 1-3 weeks)"
        lo="${range% *}"
        hi="${range#* }"
        [ -n "$source" ] || source=guess
        rows="$rows$tag"$'\t'"$name"$'\t-\t'"$lo"$'\t'"$hi"$'\t'"$source"$'\n'
        ;;
      *) est_die "line $n: tag '$tag' is not Agent, Human or Wait" ;;
    esac
  done
  [ -n "$rows" ] || est_die "no tasks on stdin (name TAB tag TAB size|range [TAB source])"

  est_state_init
  project="$(est_project)"
  export EST_ROWS="$rows"

  printf '%s project: %s\n' "$EST_PLAN_MARKER" "$project"
  LC_ALL=C awk "$EST_AWK_FMT"'
    BEGIN {
      n = split(ENVIRON["EST_ROWS"], r, "\n")
      for (i = 1; i <= n; i++) {
        if (r[i] == "") continue
        split(r[i], f, "\t")
        printf "%-6s %-18s %s  (%s)\n", f[1], range(f[4], f[5]), f[2], f[6]
        lo[f[1]] += f[4]; hi[f[1]] += f[5]; seen[f[1]] = 1
      }
      line = ""
      split("Agent Human Wait", tags, " ")
      for (i = 1; i <= 3; i++) {
        t = tags[i]
        if (!seen[t]) continue
        line = line (line == "" ? "" : ", ") t " " range(lo[t], hi[t])
      }
      print "Total  " line
    }'

  # shellcheck disable=SC2016  # reason: an awk program, $n are awk fields
  est_record_rewrite '
    BEGIN {
      n = split(ENVIRON["EST_ROWS"], r, "\n")
      for (i = 1; i <= n; i++) if (r[i] != "") { split(r[i], f, "\t"); drop[f[2]] = 1 }
    }
    !($2 == p && ($3 in drop) && $11 == "open") { print }
    END {
      for (i = 1; i <= n; i++) {
        if (r[i] == "") continue
        split(r[i], f, "\t")
        print now, p, f[2], f[1], f[3], f[4], f[5], "-", f[6], 0, "open"
      }
    }' -v p="$project" -v now="$(est_now)"
}
