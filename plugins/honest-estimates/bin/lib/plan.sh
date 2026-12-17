#!/usr/bin/env bash

# `est plan`: turn a tagged task list into a breakdown with a range and a
# source on every task, totals per tag, and open entries in the Track record.

# The line `est check` looks for to know a reply carries a breakdown.
EST_PLAN_MARKER='[est plan]'

# Print "low high source" for an Agent task of size S, M or L. With at least
# 5 measured Agent tasks of that size in the Track record (any project), the
# range is the middle 80% of the last 20 (ADR 0011); below that, the shipped
# default.
est_agent_range() {
  local size="$1" file measured=""
  file="$(est_record_path)"
  if [ -f "$file" ]; then
    measured="$(grep -v '^#' "$file" | LC_ALL=C awk -F '\t' -v s="$size" '
      $4 == "Agent" && $5 == s && $11 == "done" && $8 ~ /^[0-9]+$/ { a[++n] = $8 + 0 }
      END {
        if (n < 5) exit
        m = 0
        for (i = (n > 20 ? n - 19 : 1); i <= n; i++) b[++m] = a[i]
        for (i = 2; i <= m; i++) {
          v = b[i]; j = i - 1
          while (j >= 1 && b[j] > v) { b[j + 1] = b[j]; j-- }
          b[j + 1] = v
        }
        lo = int(0.1 * (m - 1))
        hi = 0.9 * (m - 1); if (hi > int(hi)) hi = int(hi) + 1
        print b[lo + 1], b[hi + 1], "record, " m " tasks"
      }')"
  fi
  if [ -n "$measured" ]; then
    printf '%s\n' "$measured"
    return
  fi
  case "$size" in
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
        print now, p, f[2], f[1], f[3], f[4], f[5], "-", f[6], 0, "open", mode
      }
    }' -v p="$project" -v now="$(est_now)" -v mode="$(est_mode)"
}
