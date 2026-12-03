#!/usr/bin/env bash

# `nz run` and `nz clean` for processes (ADR 0001, 0002). Sourced by bin/nz
# after common.sh, ledger.sh and proc.sh.

# Usage: nz_run -- <cmd> [args...]
# Run a command in its own process group, record it in the Ledger as Owned,
# and pass through its output and exit code. The command is held (blocked on a
# FIFO, exec'd only afterwards) until its Ledger line is written, so even an
# instant command is recorded with a real start time. If the Ledger is
# refused, the command does not run.
nz_run() {
  [[ "${1:-}" == "--" ]] && shift
  if [[ $# -eq 0 ]]; then
    printf '%s\n' "usage: nz run -- <cmd> [args...]" >&2
    return 2
  fi
  nz_ledger_init || return 1

  local tmp fifo pid start pgid now rc marker
  marker="$(nz_marker_new)"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/nz-run.XXXXXX")" || return 1
  fifo="$tmp/go"
  mkfifo "$fifo" || { rm -rf "$tmp"; return 1; }

  # Job control makes the background job its own process group leader.
  set -m
  (
    exec 3< "$fifo"
    read -r _ <&3
    exec 3<&-
    export "$NZ_MARKER_VAR=$marker"
    exec "$@"
  ) &
  pid=$!
  set +m

  exec 4> "$fifo"
  start="$(nz_proc_start_time "$pid")" || start=""
  pgid="$(nz_proc_pgid "$pid")" || pgid=""
  now="$(date +%s)"
  if [[ -z "$start" || -z "$pgid" ]] ||
    ! nz_ledger_append process "$pid" "$start" "$pgid" "$*" "$now" Owned; then
    printf '%s\n' "nz: could not record the command in the Ledger; not running it" >&2
    exec 4>&-
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -rf "$tmp"
    return 1
  fi
  printf 'go\n' >&4
  exec 4>&-

  # Ctrl-C and SIGTERM to nz reach the command's group, which nz left.
  trap 'kill -TERM -- "-$pgid" 2>/dev/null' INT TERM
  while :; do
    wait "$pid"
    rc=$?
    kill -0 "$pid" 2>/dev/null || break
  done
  trap - INT TERM
  nz_marker_record "$marker" "$*"
  rm -rf "$tmp"
  return "$rc"
}

# True if the group id is one `nz clean` may signal: a plain number above 1
# that is not the group nz itself runs in.
nz_clean_safe_pgid() {
  local pgid="$1" own
  [[ "$pgid" =~ ^[0-9]+$ ]] || return 1
  (( pgid > 1 )) || return 1
  own="$(nz_proc_pgid "$$")" || return 1
  [[ "$pgid" != "$own" ]]
}

# Succeed while any group in the space-separated list has a live member.
nz_clean_any_alive() {
  local g
  for g in $1; do
    if nz_proc_group_alive "$g"; then
      return 0
    fi
  done
  return 1
}

# nz clean: remove this session's Owned process groups.
# SIGTERM each group, wait up to 5 s, then SIGKILL what is left. Before
# signalling, each entry's identity is checked again (nz_proc_identity): a
# reused PID drops the entry and is never signalled. Handled entries leave the
# Ledger. Refuses (non-zero, nothing killed) a Ledger that fails the checks.
nz_clean() {
  nz_ledger_check || return 1
  local lines
  lines="$(nz_ledger_read)" || return 1

  local groups="" keep="" line
  local kind pid start pgid state verdict
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    IFS=$'\t' read -r kind pid start pgid _ _ state <<< "$line"
    if [[ "$kind" != "process" || "$state" != "Owned" ]]; then
      keep+="$line"$'\n'
      continue
    fi
    if ! nz_clean_safe_pgid "$pgid" || [[ ! "$pid" =~ ^[0-9]+$ ]]; then
      printf 'nz: dropping Ledger entry with an unusable pid or group (%s)\n' "$pid" >&2
      continue
    fi
    verdict="$(nz_proc_identity "$pid" "$start" "$pgid")"
    case "$verdict" in
      same | leader-gone)
        case " $groups " in
          *" $pgid "*) ;;
          *) groups+="$pgid " ;;
        esac
        ;;
      reused)
        printf 'nz: pid %s now has a different start time; dropping the entry, not killing\n' "$pid" >&2
        ;;
    esac
  done <<< "$lines"

  if [[ -n "$groups" ]]; then
    local g i
    for g in $groups; do
      kill -TERM -- "-$g" 2>/dev/null
    done
    i=0
    while (( i < 50 )) && nz_clean_any_alive "$groups"; do
      sleep 0.1
      i=$((i + 1))
    done
    for g in $groups; do
      if nz_proc_group_alive "$g"; then
        kill -KILL -- "-$g" 2>/dev/null
      fi
    done
  fi

  printf '%s' "$keep" | nz_ledger_replace
}
