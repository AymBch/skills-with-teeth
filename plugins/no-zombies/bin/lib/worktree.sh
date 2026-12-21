#!/usr/bin/env bash

# Git worktrees the agent made (spec story 12). Sourced by bin/nz after
# common.sh and ledger.sh.
#
# `nz run -- git worktree add ...` records the new worktree in the Ledger as
# kind "worktree" (path in the command field, state Owned). `nz clean` only
# signals process entries, and nothing here ever deletes a worktree: it is
# reported so uncommitted work is never lost.

# Print the path argument of a `git worktree add` command line, or nothing when
# the command is not one. Options that take a value are skipped with it.
nz_worktree_add_path() {
  [[ "${1:-}" == git ]] || return 0
  shift
  # Skip git's own options (-C <dir>, -c <k=v>) to find the subcommand.
  local dir=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -C) dir="${2:-}"; shift 2 || return 0 ;;
      -c) shift 2 || return 0 ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  [[ "${1:-}" == worktree && "${2:-}" == add ]] || return 0
  shift 2
  local path=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -b | -B | --reason) shift 2 || return 0 ;;
      --) shift; path="${1:-}"; break ;;
      -*) shift ;;
      *) path="$1"; break ;;
    esac
  done
  [[ -n "$path" ]] || return 0
  if [[ "$path" != /* ]]; then
    [[ -n "$dir" && "$dir" != /* ]] && dir="$PWD/$dir"
    path="${dir:-$PWD}/$path"
  fi
  printf '%s\n' "$path"
}

# Record the worktree made by a successful `git worktree add <args>` run.
# Never fails the caller: a Ledger problem goes to the wrap-failure log.
nz_worktree_record() {
  local path
  path="$(nz_worktree_add_path "$@")"
  [[ -n "$path" ]] || return 0
  if ! nz_ledger_append worktree - - - "$path" "$(date +%s)" Owned; then
    nz_log_wrap_failure "could not record worktree: $(nz_ledger_escape "$path")"
  fi
  return 0
}

# Print "Worktree: <path>" for each recorded worktree that still exists.
nz_worktree_report() {
  local lines line kind path
  lines="$(nz_ledger_read)" || return 0
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind _ _ _ path _ <<< "${line//$'\t'/$'\037'}"
    [[ "$kind" == worktree ]] || continue
    path="$(nz_ledger_unescape "$path")"
    [[ -d "$path" ]] || continue
    printf 'Worktree: %s (never deleted)\n' "$path"
  done <<< "$lines"
}
