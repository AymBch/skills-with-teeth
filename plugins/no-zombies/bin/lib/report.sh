#!/usr/bin/env bash

# `nz keep`, `nz release` and `nz report` (ADR 0002). Sourced by bin/nz after
# common.sh, ledger.sh and proc.sh.
#
# A Kept entry has the state "Kept:<escaped reason>" in the Ledger. `nz clean`
# only signals state "Owned", so a Kept entry survives it untouched.

# Rewrite the session's Ledger, changing the state of the process entry whose
# pid is <id> and whose current state is <from> ("Owned" or "Kept", matched as
# a prefix of the state field) to <new-state>. Returns 1 when no entry matches.
nz_set_state() {
  local id="$1" from="$2" new="$3"
  nz_ledger_check || return 1
  local lines out="" line found=0
  local kind pid start pgid cmd time state
  lines="$(nz_ledger_read)" || return 1
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind pid start pgid cmd time state <<< "${line//$'\t'/$'\037'}"
    if [[ $found -eq 0 && "$kind" == "process" && "$pid" == "$id" ]]; then
      if [[ "$from" == "Owned" && "$state" == "Owned" ]] ||
        [[ "$from" == "Kept" && "$state" == Kept:* ]]; then
        found=1
        line="$kind"$'\t'"$pid"$'\t'"$start"$'\t'"$pgid"$'\t'"$cmd"$'\t'"$time"$'\t'"$new"
      fi
    fi
    out+="$line"$'\n'
  done <<< "$lines"
  if [[ $found -eq 0 ]]; then
    return 1
  fi
  printf '%s' "$out" | nz_ledger_replace
}

# nz keep <id> "<reason>": mark an Owned process (id = its pid) as Kept.
nz_keep() {
  if [[ $# -ne 2 || -z "${2//[[:space:]]/}" ]]; then
    printf '%s\n' 'usage: nz keep <id> "<reason>" (a reason is required)' >&2
    return 2
  fi
  local id="$1" reason="$2"
  if [[ ! "$id" =~ ^[0-9]+$ ]]; then
    printf 'nz: %s is not an id (use the pid shown by nz report)\n' "$id" >&2
    return 2
  fi
  if ! nz_set_state "$id" Owned "Kept:$(nz_ledger_escape "$reason")"; then
    printf 'nz: no Owned entry with id %s in this session\n' "$id" >&2
    return 1
  fi
  printf 'kept %s: %s\n' "$id" "$reason"
}

# nz release <id>: make a Kept entry Owned again.
nz_release() {
  if [[ $# -ne 1 ]]; then
    printf '%s\n' "usage: nz release <id>" >&2
    return 2
  fi
  local id="$1"
  if [[ ! "$id" =~ ^[0-9]+$ ]]; then
    printf 'nz: %s is not an id (use the pid shown by nz report)\n' "$id" >&2
    return 2
  fi
  if ! nz_set_state "$id" Kept "Owned"; then
    printf 'nz: no Kept entry with id %s in this session\n' "$id" >&2
    return 1
  fi
  printf 'released %s\n' "$id"
}

# Print the Ledger dir's wrap failures, one reason per line. With "new" print
# only lines past the per-session marker (count of lines already shown). The
# log is shared across sessions and is never modified here.
nz_report_failures() {
  local file seen=0 marker
  file="$(nz_ledger_dir)/wrap-failures.log"
  [[ -f "$file" && ! -L "$file" ]] || return 0
  if [[ "${1:-}" == new ]]; then
    marker="$(nz_ledger_dir)/${NZ_SESSION}.wfseen"
    if [[ -f "$marker" && ! -L "$marker" ]]; then
      seen="$(tr -dc '0-9' < "$marker")"
    fi
    [[ -n "$seen" ]] || seen=0
    tail -n +"$((seen + 1))" "$file" | cut -f2-
  else
    cut -f2- "$file"
  fi
}

# Record that this session has now seen every line of the wrap-failure log.
nz_report_mark_seen() {
  local file marker n
  file="$(nz_ledger_dir)/wrap-failures.log"
  marker="$(nz_ledger_dir)/${NZ_SESSION}.wfseen"
  [[ -f "$file" && ! -L "$file" && ! -L "$marker" ]] || return 0
  n="$(wc -l < "$file" | tr -d ' ')"
  printf '%s\n' "$n" > "$marker" 2>/dev/null || true
}

# Print the Owned and Kept entries of this session's Ledger that are still
# running, then its worktrees, one line each.
nz_report_session() {
  nz_ledger_check || return 1
  local lines line verdict kind pid start pgid cmd state
  lines="$(nz_ledger_read)" || return 1
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind pid start pgid cmd _ state <<< "${line//$'\t'/$'\037'}"
    [[ "$kind" == "process" && "$pid" =~ ^[0-9]+$ ]] || continue
    verdict="$(nz_proc_identity "$pid" "$start" "$pgid")"
    [[ "$verdict" == "same" || "$verdict" == "leader-gone" ]] || continue
    case "$state" in
      Owned) printf 'Owned: %s %s\n' "$pid" "$(nz_ledger_unescape "$cmd")" ;;
      Kept:*) printf 'Kept: %s %s (reason: %s)\n' "$pid" "$(nz_ledger_unescape "$cmd")" "$(nz_ledger_unescape "${state#Kept:}")" ;;
    esac
  done <<< "$lines"
  nz_worktree_report
}

# nz report [--quiet]: list what is Owned and Kept (with reason) and still
# running in this session (with no NZ_SESSION, plain mode: in every session), plus wrap failures and (plain mode only) Suspects. Plain mode prints everything.
# --quiet prints at most one line, and nothing when nothing needs attention;
# it counts only wrap failures this session has not yet been shown (a marker
# file per session) and never modifies the shared log.
nz_report() {
  local quiet=0
  case "${1:-}" in
    "") ;;
    --quiet) quiet=1 ;;
    *) printf '%s\n' "usage: nz report [--quiet]" >&2; return 2 ;;
  esac
  local text="" part file line
  if [[ -z "${NZ_SESSION:-}" && $quiet -eq 0 ]]; then
    # No session: run from the user's own terminal, or on Codex, where no
    # command carries one. List every session's Ledger.
    for file in "$(nz_ledger_dir)"/*.tsv; do
      [[ -e "$file" || -L "$file" ]] || continue
      part="$(NZ_SESSION="$(basename "$file" .tsv)"; nz_report_session)" || return 1
      [[ -z "$part" ]] || text+="$part"$'\n'
    done
  else
    part="$(nz_report_session)" || return 1
    [[ -z "$part" ]] || text+="$part"$'\n'
  fi
  local owned kept nwt
  owned="$(printf '%s' "$text" | grep -c '^Owned: ' || true)"
  kept="$(printf '%s' "$text" | grep -c '^Kept: ' || true)"
  nwt="$(printf '%s' "$text" | grep -c '^Worktree: ' || true)"

  local failures nfail=0
  if [[ $quiet -eq 1 ]]; then
    failures="$(nz_report_failures new)"
  else
    failures="$(nz_report_failures)"
  fi
  if [[ -n "$failures" ]]; then
    nfail="$(printf '%s\n' "$failures" | wc -l | tr -d ' ')"
    while IFS= read -r line; do
      text+="Wrap failure: $line"$'\n'
    done <<< "$failures"
  fi

  local sock=0
  nz_sockets_counts && sock=1

  if [[ $quiet -eq 0 ]]; then
    if [[ -z "$text" ]]; then
      printf '%s\n' "Nothing Owned or Kept is running; no wrap failures."
    else
      printf '%s' "$text"
    fi
    [[ $sock -eq 0 ]] || nz_sockets_report
    nz_suspect_report
    return 0
  fi

  local sock_high=0
  [[ $sock -eq 1 ]] && nz_sockets_over_limit && sock_high=1
  [[ -n "$text" || $sock_high -eq 1 ]] || return 0
  local parts=""
  (( owned > 0 )) && parts+="$owned Owned, "
  (( kept > 0 )) && parts+="$kept Kept, "
  (( nwt > 0 )) && parts+="$nwt worktree, "
  (( nfail > 0 )) && parts+="$nfail wrap failed, "
  (( sock_high > 0 )) && parts+="sockets high ($NZ_SOCK_TW TIME_WAIT, $NZ_SOCK_EST ESTABLISHED), "
  printf 'no-zombies: %s(run nz report for details)\n' "$parts"
  nz_report_mark_seen
  return 0
}
