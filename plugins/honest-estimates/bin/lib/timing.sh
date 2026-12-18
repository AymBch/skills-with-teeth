#!/usr/bin/env bash

# Agent time, measured by hooks (ADR 0013). The agent only names the active
# task; the hooks write ticks and `est done` turns them into minutes.
#
# active.tsv: project, task, start (epoch). One active task per project.
# ticks.tsv:  epoch, session, event (work, idle, end), project. Written only
#             while the project has an active task.
# pending.tsv: project, task, tag, low, high, actual, sessions. Tasks closed
#             since the last Stop report.
# hooks.tsv:  host, epoch. When each agent host's hooks last ran, for doctor.

est_active_path() { printf '%s\n' "$(est_state_dir)/active.tsv"; }
est_ticks_path() { printf '%s\n' "$(est_state_dir)/ticks.tsv"; }
est_pending_path() { printf '%s\n' "$(est_state_dir)/pending.tsv"; }
est_hooks_path() { printf '%s\n' "$(est_state_dir)/hooks.tsv"; }

# Note that the hooks of a host (claude, codex, copilot) just ran.
est_hooks_seen() {
  local file
  est_state_init
  file="$(est_hooks_path)"
  {
    [ -f "$file" ] && LC_ALL=C awk -F '\t' -v h="$1" '$1 != h' "$file"
    printf '%s\t%s\n' "$1" "$(est_now)"
  } > "$file.tmp.$$" && mv "$file.tmp.$$" "$file"
}

# Print the active task of a project, or nothing.
est_active_task() {
  local file
  file="$(est_active_path)"
  [ -f "$file" ] || return 0
  LC_ALL=C awk -F '\t' -v p="$1" '$1 == p { print $2 }' "$file"
}

est_start() {
  local task="$1" project entry tag active
  est_state_init
  project="$(est_project)"
  entry="$(est_record_find_open "$project" "$task")"
  [ -n "$entry" ] || est_die "no open task '$task' in project $project; run est plan first"
  tag="$(printf '%s\n' "$entry" | cut -f4)"
  [ "$tag" = Agent ] || est_die "'$task' is a $tag task; hooks only measure Agent tasks, so log its real time with est log"
  est_lock
  active="$(est_active_task "$project")"
  if [ -n "$active" ] && [ "$active" != "$task" ]; then
    est_unlock
    est_die "'$active' is still active in $project; run est done $active first"
  fi
  if [ -z "$active" ]; then
    printf '%s\t%s\t%s\n' "$project" "$task" "$(est_now)" >> "$(est_active_path)"
  fi
  est_unlock
  printf 'started: %s (%s)\n' "$task" "$project"
}

# est tick <work|idle|end> --session <id> [--host <host>]. Cheap and silent:
# hooks call it on every turn. --host also notes that host's hooks ran.
est_tick() {
  local event="${1:-}" session="" host=""
  shift || true
  case "$event" in work|idle|end) ;; *) est_usage ;; esac
  while [ "$#" -ge 2 ]; do
    case "$1" in
      --session) session="$2" ;;
      --host) host="$2" ;;
      *) est_usage ;;
    esac
    shift 2
  done
  [ "$#" -eq 0 ] || est_usage
  case "$session" in
    ''|*[!A-Za-z0-9._-]*) est_usage ;;
  esac
  case "$host" in
    '') ;;
    claude|codex|copilot) est_hooks_seen "$host" ;;
    *) est_usage ;;
  esac
  [ -f "$(est_active_path)" ] || return 0
  local project
  project="$(est_project)"
  [ -n "$(est_active_task "$project")" ] || return 0
  printf '%s\t%s\t%s\t%s\n' "$(est_now)" "$session" "$event" "$project" >> "$(est_ticks_path)"
}

# Print "seconds sessions" of Agent time for a project between start and now.
# A session's first tick being idle means it was mid-turn when the task
# started; work never closed ends at now; overlapping sessions are merged.
# No tick at all since start means start and done fell in one reply: the
# whole interval counts, as one session.
est_agent_seconds() {
  local project="$1" start="$2" now="$3" ticks
  ticks="$(est_ticks_path)"
  if [ ! -f "$ticks" ] || ! LC_ALL=C awk -F '\t' -v p="$project" '$4 == p { found = 1; exit } END { exit !found }' "$ticks"; then
    if [ "$now" -gt "$start" ]; then printf '%s 1\n' "$((now - start))"; else printf '0 0\n'; fi
    return 0
  fi
  LC_ALL=C awk -F '\t' -v OFS='\t' -v p="$project" '$4 == p { print $1, $2, $3 }' "$ticks" \
    | LC_ALL=C sort -t "$(printf '\t')" -k2,2 -k1,1n \
    | LC_ALL=C awk -F '\t' -v OFS='\t' -v start="$start" -v now="$now" '
        function flush() { if (cur != "" && open >= 0) print open, now, cur }
        {
          if ($2 != cur) { flush(); cur = $2; open = -1; first = 1 }
          t = $1 + 0; if (t < start) t = start
          if ($3 == "work") { if (open < 0) open = t }
          else if (open >= 0) { print open, t, cur; open = -1 }
          else if (first && $3 == "idle") print start, t, cur
          first = 0
        }
        END { flush() }' \
    | LC_ALL=C sort -t "$(printf '\t')" -k1,1n \
    | LC_ALL=C awk -F '\t' '
        $2 > $1 {
          sess[$3] = 1
          if (!have) { cs = $1; ce = $2; have = 1 }
          else if ($1 <= ce) { if ($2 > ce) ce = $2 }
          else { tot += ce - cs; cs = $1; ce = $2 }
        }
        END { if (have) tot += ce - cs; n = 0; for (k in sess) n++; print tot + 0, n }'
}

# Drop a project's lines from a state file (column col holds the project).
est_drop_project() {
  local file="$1" col="$2" project="$3"
  [ -f "$file" ] || return 0
  LC_ALL=C awk -F '\t' -v c="$col" -v p="$project" '$c != p' "$file" > "$file.tmp.$$" \
    && mv "$file.tmp.$$" "$file"
}

est_done() {
  local task="$1" project active start now measured seconds sessions minutes entry
  est_state_init
  project="$(est_project)"
  active="$(est_active_task "$project")"
  [ "$active" = "$task" ] || est_die "'$task' is not the active task in $project${active:+ (active: $active)}"
  start="$(LC_ALL=C awk -F '\t' -v p="$project" '$1 == p { print $3 }' "$(est_active_path)")"
  now="$(est_now)"
  measured="$(est_agent_seconds "$project" "$start" "$now")"
  seconds="${measured% *}"
  sessions="${measured#* }"
  minutes=$(((seconds + 30) / 60))
  [ "$seconds" -gt 0 ] && [ "$minutes" -eq 0 ] && minutes=1

  entry="$(est_record_find_open "$project" "$task")"
  # shellcheck disable=SC2016  # reason: an awk program, $n are awk fields
  est_record_rewrite '
    $2 == p && $3 == t && $11 == "open" { $8 = m; $10 = s; $11 = "done"; $12 = mode }
    { print }' -v p="$project" -v t="$task" -v m="$minutes" -v s="$sessions" -v mode="$(est_mode)"

  est_lock
  est_drop_project "$(est_active_path)" 1 "$project"
  est_drop_project "$(est_ticks_path)" 4 "$project"
  if [ -n "$entry" ]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$project" "$task" "$(printf '%s\n' "$entry" | cut -f4)" \
      "$(printf '%s\n' "$entry" | cut -f6)" "$(printf '%s\n' "$entry" | cut -f7)" "$minutes" "$sessions" \
      >> "$(est_pending_path)"
  fi
  est_unlock

  LC_ALL=C awk -v t="$task" -v m="$minutes" -v s="$sessions" "$EST_AWK_FMT"' BEGIN {
    printf "done: %s, took %s over %d session%s\n", t, fmt(m), s, (s == 1 ? "" : "s") }'
}

# est log <task> <duration> [--source <text>]: the real time of a Human or
# Wait task, which no hook can see.
est_log() {
  local task="${1:-}" duration="${2:-}" source=logged project entry tag minutes
  [ -n "$task" ] && [ -n "$duration" ] || est_usage
  shift 2
  if [ "$#" -gt 0 ]; then
    [ "$1" = --source ] && [ "$#" -eq 2 ] && [ -n "$2" ] || est_usage
    source="$(printf '%s' "$2" | tr '\t\n' '  ')"
  fi
  minutes="$(est_dur_parse "$duration")" || est_die "'$duration' is not a duration (like 90min, 3h or 2 weeks)"
  est_state_init
  project="$(est_project)"
  entry="$(est_record_find_open "$project" "$task")"
  [ -n "$entry" ] || est_die "no open task '$task' in project $project; run est plan first"
  tag="$(printf '%s\n' "$entry" | cut -f4)"
  [ "$tag" != Agent ] || est_die "'$task' is an Agent task; hooks measure it, so close it with est done"

  # shellcheck disable=SC2016  # reason: an awk program, $n are awk fields
  est_record_rewrite '
    $2 == p && $3 == t && $11 == "open" { $8 = m; $9 = src; $10 = "-"; $11 = "done"; $12 = mode }
    { print }' -v p="$project" -v t="$task" -v m="$minutes" -v src="$source" -v mode="$(est_mode)"
  est_lock
  printf '%s\t%s\t%s\t%s\t%s\t%s\t-\n' "$project" "$task" "$tag" \
    "$(printf '%s\n' "$entry" | cut -f6)" "$(printf '%s\n' "$entry" | cut -f7)" "$minutes" \
    >> "$(est_pending_path)"
  est_unlock
  LC_ALL=C awk -v t="$task" -v m="$minutes" "$EST_AWK_FMT"' BEGIN { printf "logged: %s, took %s\n", t, fmt(m) }'
}
