#!/usr/bin/env bash

# Session marker for the no-zombies `nz` CLI (ADR 0001, 0004). Sourced by
# bin/nz after ledger.sh and proc.sh.
#
# A process that leaves its group (`nohup … &`, `setsid`, a double-forking
# daemon) escapes the group kill but keeps its environment. `nz run` exports a
# marker variable with a value unique to that run; after the command returns,
# every process still carrying that exact variable is added to the Ledger as
# Owned. Where a process's environment cannot be read, it is not added.

NZ_MARKER_VAR="NZ_SESSION_MARKER"

# Print a fresh marker value, unique to this `nz run`.
nz_marker_new() {
  printf 'nz-%s-%s-%s%s\n' "$$" "$(date +%s)" "$RANDOM" "$RANDOM"
}

# Succeed if the process <pid> carries <VAR>=<value> in its environment.
# Linux reads <proc>/<pid>/environ (<proc> is /proc; NZ_PROC_DIR overrides it
# for tests); macOS uses `ps -E`. An unreadable environment is a failure: no
# guessing.
nz_marker_has() {
  local pid="$1" entry="$2" pd="${NZ_PROC_DIR:-/proc}"
  if [[ -d "$pd/self" ]]; then
    [[ -r "$pd/$pid/environ" ]] || return 1
    # 2>/dev/null first: redirections apply left to right, and the open
    # can fail even when -r passed (another user's process, ptrace rules).
    tr '\0' '\n' 2>/dev/null < "$pd/$pid/environ" | grep -qxF -- "$entry"
    return
  fi
  LC_ALL=C ps -E -ww -o command= -p "$pid" 2>/dev/null |
    awk -v e="$entry" '{ for (i = 1; i <= NF; i++) if ($i == e) f = 1 } END { exit !f }'
}

# Print the PIDs (one per line) of live, non-zombie processes whose
# environment carries the marker <value>. The calling shell is never listed.
nz_marker_pids() {
  local entry="$NZ_MARKER_VAR=$1" pid
  nz_marker_candidates "$entry" |
    while read -r pid; do
      [[ "$pid" == "$$" ]] && continue
      if nz_marker_has "$pid" "$entry"; then
        printf '%s\n' "$pid"
      fi
    done
}

# Print the PIDs that may carry <VAR>=<value>; nz_marker_has decides. Linux:
# every live process, since reading /proc is cheap. macOS: one `ps` call shows
# every environment, where a call per process takes seconds on a busy machine.
# A line that does not start with a PID and a state belongs to the process
# above it (a newline in an argument or a variable).
nz_marker_candidates() {
  if [[ -d "${NZ_PROC_DIR:-/proc}/self" ]]; then
    LC_ALL=C ps -A -o pid= -o stat= 2>/dev/null | awk '$2 !~ /^Z/ { print $1 }'
    return
  fi
  LC_ALL=C ps -A -E -ww -o pid= -o stat= -o command= 2>/dev/null |
    awk -v e="$1" '
      $1 ~ /^[0-9]+$/ && $2 ~ /^[A-Z?][A-Za-z<>+]*$/ { pid = $1; zombie = ($2 ~ /^Z/) }
      pid != "" && !zombie && !(pid in seen) {
        for (i = 1; i <= NF; i++) if ($i == e) { seen[pid] = 1; print pid; break }
      }'
}

# Add every process carrying marker <value> to the Ledger as Owned, unless a
# Ledger line already has the same pid and start time. <command> is the text
# recorded for them.
nz_marker_record() {
  local value="$1" cmd="$2" known pid start pgid now
  known="$(nz_ledger_read | awk -F'\t' '{ print $2 "\t" $3 }')" || return 1
  now="$(date +%s)"
  for pid in $(nz_marker_pids "$value"); do
    start="$(nz_proc_start_time "$pid")" || continue
    pgid="$(nz_proc_pgid "$pid")" || continue
    case $'\n'"$known"$'\n' in
      *$'\n'"$pid"$'\t'"$start"$'\n'*) continue ;;
    esac
    nz_ledger_append process "$pid" "$start" "$pgid" "$cmd (detached)" "$now" Owned
  done
}
