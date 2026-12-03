#!/usr/bin/env bash

# Process identity for the no-zombies `nz` CLI (ADR 0001, 0004). Sourced by
# bin/nz. Everything goes through `ps` options that BSD (macOS) and GNU
# (procps) share: -p, -A and the keywords lstart, pgid, stat.
#
# Identity of a process = PID plus start time. A PID alone proves nothing: the
# kernel reuses PIDs. The start time is the `ps` lstart string with blanks
# squeezed, read under LC_ALL=C so it is the same text every time.

# Print the start time of a PID. Returns 1 (prints nothing) if no such process.
nz_proc_start_time() {
  local out
  out="$(LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | awk '{$1=$1; print}')"
  [[ -n "$out" ]] || return 1
  printf '%s\n' "$out"
}

# Print the process group id of a PID. Returns 1 if no such process.
nz_proc_pgid() {
  local out
  out="$(LC_ALL=C ps -o pgid= -p "$1" 2>/dev/null | tr -d ' ')"
  [[ -n "$out" ]] || return 1
  printf '%s\n' "$out"
}

# Succeed if the process group still has a live member. Zombies (defunct,
# waiting to be reaped) do not count: they cannot be killed any further.
nz_proc_group_alive() {
  LC_ALL=C ps -A -o pgid= -o stat= 2>/dev/null |
    awk -v g="$1" '$1 == g && $2 !~ /^Z/ { found = 1 } END { exit !found }'
}

# Print what a Ledger entry (pid, start time, pgid) is now, one word:
#   same    the PID still has the recorded start time and group: Owned
#   reused  the PID is alive with another start time or group: not ours
#   leader-gone  the PID is gone but its group still has members: still ours
#           (a group id cannot be reused as a PID while the group exists)
#   gone    nothing left
nz_proc_identity() {
  local pid="$1" start="$2" pgid="$3" cur_start cur_pgid
  if cur_start="$(nz_proc_start_time "$pid")"; then
    cur_pgid="$(nz_proc_pgid "$pid")" || cur_pgid=""
    if [[ "$cur_start" == "$start" && "$cur_pgid" == "$pgid" ]]; then
      printf '%s\n' "same"
    else
      printf '%s\n' "reused"
    fi
  elif nz_proc_group_alive "$pgid"; then
    printf '%s\n' "leader-gone"
  else
    printf '%s\n' "gone"
  fi
}
