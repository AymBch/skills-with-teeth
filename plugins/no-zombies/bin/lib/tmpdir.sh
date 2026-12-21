#!/usr/bin/env bash

# Per-session temp dir for the no-zombies `nz` CLI. Sourced by bin/nz after
# common.sh, ledger.sh and proc.sh.
#
# Wrapped commands run with TMPDIR pointing at one dir per session, recorded in
# the Ledger as a "tmpdir" line (the path is the command field, state Owned).
# `nz clean` deletes exactly that path, and keeps it while a Kept process of
# the session is still running.
#
# Limit: macOS mktemp ignores TMPDIR (even with -t), so only tools that honour
# TMPDIR land in the session dir.

# Name prefix of every session temp dir.
NZ_TMPDIR_PREFIX="nz-session."

# The session temp dir, set by nz_tmpdir_ensure; exported so wrapped commands see it.
export NZ_SESSION_TMP=""

# Succeed if the path is one nz created: absolute, no "..", the nz-session
# prefix, a real directory (not a symlink).
nz_tmpdir_safe_path() {
  local p="$1"
  [[ "$p" == /* && "$p" != *..* ]] || return 1
  [[ "$(basename "$p")" == "$NZ_TMPDIR_PREFIX"* ]] || return 1
  [[ -d "$p" && ! -L "$p" ]]
}

# Set NZ_SESSION_TMP to the session temp dir, creating it (0700) and recording
# it in the Ledger on first use. Non-zero, nothing set, if that cannot be done.
nz_tmpdir_ensure() {
  nz_ledger_init || return 1
  local line kind path
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind _ _ _ path _ _ <<< "${line//$'\t'/$'\037'}"
    [[ "$kind" == "tmpdir" ]] || continue
    path="$(nz_ledger_unescape "$path")"
    if nz_tmpdir_safe_path "$path"; then
      NZ_SESSION_TMP="$path"
      return 0
    fi
  done <<< "$(nz_ledger_read)"

  local made
  made="$(umask 077; mktemp -d "${TMPDIR:-/tmp}/${NZ_TMPDIR_PREFIX}XXXXXX")" || return 1
  if ! nz_ledger_append tmpdir - - - "$made" "$(date +%s)" Owned; then
    rmdir "$made"
    return 1
  fi
  NZ_SESSION_TMP="$made"
}

# True if a Kept process line among the stdin lines is still running.
nz_tmpdir_kept_alive() {
  local line kind pid start pgid state
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind pid start pgid _ _ state <<< "${line//$'\t'/$'\037'}"
    [[ "$kind" == "process" && "$state" == Kept:* ]] || continue
    [[ "$pid" =~ ^[0-9]+$ && "$pgid" =~ ^[0-9]+$ ]] || continue
    case "$(nz_proc_identity "$pid" "$start" "$pgid")" in
      same) return 0 ;;
      leader-gone) nz_proc_group_alive "$pgid" && return 0 ;;
    esac
  done
  return 1
}

# Filter Ledger lines (arg 1, one per line): delete each tmpdir entry's path
# and drop the line, unless a Kept process is still running (then the line
# stays). A path that fails nz_tmpdir_safe_path is never deleted; its line is
# dropped with a note. Prints the lines that remain. Deletion never follows
# symlinks inside the dir.
nz_tmpdir_clean_lines() {
  local lines="$1" line kind path hold=0
  if nz_tmpdir_kept_alive <<< "$lines"; then
    hold=1
  fi
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    # Tab is IFS whitespace, so empty fields would collapse: split on \037.
    IFS=$'\037' read -r kind _ _ _ path _ _ <<< "${line//$'\t'/$'\037'}"
    if [[ "$kind" != "tmpdir" ]] || (( hold )); then
      printf '%s\n' "$line"
      continue
    fi
    path="$(nz_ledger_unescape "$path")"
    if nz_tmpdir_safe_path "$path"; then
      rm -rf -- "$path"
    elif [[ -e "$path" || -L "$path" ]]; then
      printf 'nz: not deleting %s: not a session temp dir\n' "$path" >&2
    fi
  done <<< "$lines"
}
