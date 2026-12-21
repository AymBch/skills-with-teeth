#!/usr/bin/env bash

# `nz run` and `nz clean` for processes (ADR 0001, 0002). Sourced by bin/nz
# after common.sh, ledger.sh and proc.sh.

# Usage: nz_run -- <cmd> [args...]
# Run a command in its own process group, record it in the Ledger as Owned,
# and pass through its output and exit code. The command is held (blocked on a
# FIFO, exec'd only afterwards) until its Ledger line is written, so even an
# instant command is recorded with a real start time. If the Ledger is
# refused, the command does not run, unless NZ_FAIL_OPEN=1 (set by the hook
# wrapper, ADR 0007): then the failure goes to wrap-failures.log and the
# command runs unrecorded, so a broken Ledger never blocks the agent's work.
nz_run() {
  [[ "${1:-}" == "--" ]] && shift
  if [[ $# -eq 0 ]]; then
    printf '%s\n' "usage: nz run -- <cmd> [args...]" >&2
    return 2
  fi
  local pid pgid tmp rc
  NZ_SESSION_TMP=""
  nz_tmpdir_ensure 2>/dev/null || NZ_SESSION_TMP=""
  if ! nz_run_hold "$@"; then
    if [[ "${NZ_FAIL_OPEN:-}" == "1" ]]; then
      nz_log_wrap_failure "nz run could not record the command; ran it unrecorded: $(nz_ledger_escape "$*")"
      printf '%s\n' "nz: could not record the command in the Ledger; running it unrecorded" >&2
      "$@"
      return $?
    fi
    printf '%s\n' "nz: could not record the command in the Ledger; not running it" >&2
    return 1
  fi
  pid="$NZ_RUN_PID"
  pgid="$NZ_RUN_PGID"
  tmp="$NZ_RUN_TMP"

  # Ctrl-C and SIGTERM to nz reach the command's group, which nz left.
  # Scan for the marker first, while the command and what it detached are
  # certainly alive, then signal the group (never nz's own group, never 0/1).
  # The scan after the command returns still runs and skips what is already
  # recorded.
  NZ_RUN_CMD="$*"
  trap 'nz_marker_record "$NZ_RUN_MARKER" "$NZ_RUN_CMD"; nz_clean_safe_pgid "$pgid" && kill -TERM -- "-$pgid" 2>/dev/null' INT TERM
  while :; do
    wait "$pid"
    rc=$?
    kill -0 "$pid" 2>/dev/null || break
  done
  trap - INT TERM
  nz_marker_record "$NZ_RUN_MARKER" "$*"
  rm -rf "$tmp"
  if [[ "$rc" -eq 0 ]]; then
    nz_worktree_record "$@"
  fi
  return "$rc"
}

# Start the held command and record it. On success it is running in its own
# group and its Ledger line is written; sets NZ_RUN_PID, NZ_RUN_PGID,
# NZ_RUN_TMP and NZ_RUN_MARKER (the session marker exported to the command). On failure (non-zero) nothing is left running or on disk.
nz_run_hold() {
  nz_ledger_init || return 1

  local tmp fifo pid start pgid now marker
  marker="$(nz_marker_new)"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/nz-run.XXXXXX")" || return 1
  fifo="$tmp/go"
  mkfifo "$fifo" || { rm -rf "$tmp"; return 1; }
  # A shim puts the session label on containers the command starts. No
  # docker, no shim: the command runs as it is.
  local shim
  shim="$(nz_docker_make_shim "$tmp")" || shim=""

  # Job control makes the background job its own process group leader.
  set -m
  (
    exec 3< "$fifo"
    read -r _ <&3
    exec 3<&-
    if [[ -n "${NZ_SESSION_TMP:-}" ]]; then
      export TMPDIR="$NZ_SESSION_TMP"
    fi
    export "$NZ_MARKER_VAR=$marker"
    if [[ -n "$shim" ]]; then
      PATH="$shim:$PATH"
      export PATH
    fi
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
    exec 4>&-
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -rf "$tmp"
    return 1
  fi
  printf 'go\n' >&4
  exec 4>&-
  NZ_RUN_PID="$pid"
  NZ_RUN_PGID="$pgid"
  NZ_RUN_TMP="$tmp"
  NZ_RUN_MARKER="$marker"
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
  local kind pid start pgid state verdict cids="" ckeep=""
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind pid start pgid _ _ state <<< "${line//$'\t'/$'\037'}"
    if [[ "$kind" == "container" && "$state" == "Owned" ]]; then
      cids+="$pid "
      ckeep+="$line"$'\n'
      continue
    fi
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

  keep="$(nz_tmpdir_clean_lines "$keep")"
  [[ -z "$keep" ]] || keep+=$'\n'
  # Containers last. Without a working docker the recorded containers stay in
  # the Ledger for a later sweep.
  # shellcheck disable=SC2086  # reason: cids is a list of hex ids
  if ! nz_docker_clean $cids; then
    keep+="$ckeep"
  fi

  printf '%s' "$keep" | nz_ledger_replace
}

# nz sweep: clean the Ledgers of sessions that ended without cleaning up
# (crash, kill, reboot). Records the current session as live, then for every
# other session Ledger whose recorded owner is gone (nz_session_state "dead":
# a sidecar with a dead pid or changed start time) runs nz_clean with the same
# identity checks. A live session's Ledger is never touched; a session with no
# sidecar (unknown) or an unsafe one is skipped. A swept Ledger is removed once no
# lines are left (non-Owned lines such as Kept stay), and then so is its
# sidecar.
nz_sweep() {
  nz_ledger_init || return 1
  nz_session_record || printf '%s\n' "nz: continuing the sweep without recording this session" >&2

  local dir file session state rc=0
  dir="$(nz_ledger_dir)"
  for file in "$dir"/*.tsv; do
    [[ -e "$file" || -L "$file" ]] || continue
    session="$(basename "$file" .tsv)"
    [[ "$session" != "${NZ_SESSION:-}" ]] || continue
    state="$(nz_session_state "$session")"
    [[ "$state" == "dead" ]] || continue
    if ( NZ_SESSION="$session"; nz_clean ); then
      if [[ ! -s "$file" ]]; then
        rm -f "$file" "$(nz_session_path "$session")"
      fi
    else
      rc=1
    fi
  done
  return "$rc"
}
