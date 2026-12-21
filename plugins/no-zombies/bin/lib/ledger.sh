#!/usr/bin/env bash

# Ledger storage for the no-zombies `nz` CLI (ADR 0001, 0004). Sourced by
# bin/nz after lib/common.sh.
#
# The Ledger is one tab-separated file per session, named after NZ_SESSION,
# inside the Ledger dir (nz_ledger_dir). Each line records an Owned resource:
#   kind  pid  start-time  pgid  command  start-epoch  state
# The command field is stored escaped (nz_ledger_escape) so tabs, newlines and
# \037 in it never break the TSV format; nz_ledger_unescape restores it.
#
# Safety rule (spec story 16): every function that touches the Ledger first
# checks that the dir and file are owned by the current user and not writable
# by group or others, and refuses (non-zero, nothing written) otherwise.

if ! declare -F nz_ledger_dir >/dev/null 2>&1; then
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
fi

# Print the Ledger file path for the current session ($NZ_SESSION).
# Refuses an empty id or one containing a slash (path traversal).
nz_ledger_path() {
  local session="${NZ_SESSION:-}"
  if [[ -z "$session" || "$session" == */* ]]; then
    printf '%s\n' "nz: NZ_SESSION is unset or not a plain session id" >&2
    return 1
  fi
  printf '%s/%s.tsv\n' "$(nz_ledger_dir)" "$session"
}

# Print "<uid> <octal-mode>" of a path on BSD and GNU stat alike.
nz_ledger_stat_owner_mode() {
  if stat -c '%u %a' "$1" 2>/dev/null; then
    return 0
  fi
  stat -f '%u %Lp' "$1"
}

# Check one Ledger path (dir or file): it must exist, not be a symlink, be
# owned by the current user and carry no group/other write bit.
# Prints a refusal on stderr and returns 1 on any violation.
nz_ledger_check_path() {
  local path="$1" what="$2"
  if [[ -L "$path" ]]; then
    printf 'nz: %s %s is a symlink; refusing to use the Ledger\n' "$what" "$path" >&2
    return 1
  fi
  local info uid mode
  info="$(nz_ledger_stat_owner_mode "$path")" || return 1
  uid="${info%% *}"
  mode="${info##* }"
  if [[ "$uid" != "$(id -u)" ]]; then
    printf 'nz: %s %s is not owned by the current user; refusing to use the Ledger\n' "$what" "$path" >&2
    return 1
  fi
  if [[ "$mode" == *[!0-9]* ]] || (( (8#$mode & 8#022) != 0 )); then
    printf 'nz: %s %s is writable by group or others; refusing to use the Ledger\n' "$what" "$path" >&2
    return 1
  fi
}

# Check the Ledger dir (always) and the session's Ledger file (if it exists).
nz_ledger_check() {
  local dir file
  dir="$(nz_ledger_dir)"
  if [[ -d "$dir" ]]; then
    nz_ledger_check_path "$dir" "Ledger dir" || return 1
  fi
  file="$(nz_ledger_path)" || return 1
  if [[ -e "$file" ]]; then
    nz_ledger_check_path "$file" "Ledger file" || return 1
  fi
}

# Create the Ledger dir (0700) if missing, then run the safety checks.
nz_ledger_init() {
  local dir
  dir="$(nz_ledger_dir)"
  if [[ ! -d "$dir" ]]; then
    if [[ -e "$dir" ]]; then
      printf 'nz: Ledger dir %s exists and is not a directory; refusing to use the Ledger\n' "$dir" >&2
      return 1
    fi
    if ! mkdir -p "$dir" 2>/dev/null || ! chmod 0700 "$dir"; then
      printf 'nz: cannot create Ledger dir %s\n' "$dir" >&2
      return 1
    fi
  fi
  nz_ledger_check
}

# Escape a string for one TSV field: backslash, tab, newline, carriage return
# and \037 (readers swap tabs for \037 to split a line, so a raw one would
# split the field).
nz_ledger_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\037'/\\u}"
  printf '%s' "$s"
}

# Reverse nz_ledger_escape. Sequential scan, so a literal "\n" in the original
# (stored as "\\n") is not mistaken for an escaped newline.
nz_ledger_unescape() {
  local s="$1" out="" esc
  while [[ "$s" == *\\* ]]; do
    out+="${s%%\\*}"
    s="${s#*\\}"
    esc="${s:0:1}"
    s="${s:1}"
    case "$esc" in
      t) out+=$'\t' ;;
      n) out+=$'\n' ;;
      r) out+=$'\r' ;;
      u) out+=$'\037' ;;
      \\) out+="\\" ;;
      *) out+="\\$esc" ;;
    esac
  done
  out+="$s"
  printf '%s' "$out"
}

# Append one Ledger line:
#   nz_ledger_append <kind> <pid> <start-time> <pgid> <command> <start-epoch> <state>
# The command is stored escaped. Refuses (non-zero, nothing written) when the
# Ledger dir or file fails the ownership/permission checks.
nz_ledger_append() {
  if [[ $# -ne 7 ]]; then
    printf '%s\n' "usage: nz_ledger_append <kind> <pid> <start-time> <pgid> <command> <start-epoch> <state>" >&2
    return 2
  fi
  local kind="$1" pid="$2" start="$3" pgid="$4" cmd="$5" time="$6" state="$7"
  nz_ledger_init || return 1
  local file
  file="$(nz_ledger_path)" || return 1
  if [[ ! -e "$file" ]]; then
    (umask 077; : > "$file") || return 1
    nz_ledger_check_path "$file" "Ledger file" || return 1
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$kind" "$pid" "$start" "$pgid" "$(nz_ledger_escape "$cmd")" "$time" "$state" >> "$file"
}

# Replace the session's Ledger content with stdin (kept lines, already
# escaped). Written to a 0600 temp file in the Ledger dir, then renamed over
# the Ledger, so a crash never leaves a half-written file. Refuses on failed
# safety checks.
nz_ledger_replace() {
  nz_ledger_check || return 1
  local file tmp
  file="$(nz_ledger_path)" || return 1
  [[ -e "$file" ]] || return 0
  tmp="$(umask 077; mktemp "$(nz_ledger_dir)/.replace.XXXXXX")" || return 1
  if cat > "$tmp" && mv -f "$tmp" "$file"; then
    return 0
  fi
  rm -f "$tmp"
  return 1
}

# Print the session's Ledger lines to stdout, command fields still escaped
# (use nz_ledger_unescape on field 5). An absent Ledger is empty, not an error.
nz_ledger_read() {
  nz_ledger_check || return 1
  local file
  file="$(nz_ledger_path)" || return 1
  if [[ -f "$file" ]]; then
    cat "$file"
  fi
}

# Append "<epoch> <tab> <reason>" to <Ledger dir>/wrap-failures.log, the
# record of commands that ran unwrapped or unrecorded (fail open, ADR 0007).
# Never fails and never writes in a Ledger dir that fails the safety checks.
nz_log_wrap_failure() {
  local reason="$1" dir file
  dir="$(nz_ledger_dir)"
  if [[ ! -d "$dir" ]]; then
    (umask 077; mkdir -p "$dir") 2>/dev/null || return 0
  fi
  nz_ledger_check_path "$dir" "Ledger dir" >/dev/null 2>&1 || return 0
  file="$dir/wrap-failures.log"
  [[ -L "$file" ]] && return 0
  (umask 077; printf '%s\t%s\n' "$(date +%s)" "$reason" >> "$file") 2>/dev/null
  return 0
}

# Print the session-liveness sidecar path for a session id (default: the
# current session). Refuses an empty id or one containing a slash.
nz_session_path() {
  local session="${1:-${NZ_SESSION:-}}"
  if [[ -z "$session" || "$session" == */* ]]; then
    printf '%s\n' "nz: NZ_SESSION is unset or not a plain session id" >&2
    return 1
  fi
  printf '%s/%s.session\n' "$(nz_ledger_dir)" "$session"
}

# Record that the current session is alive: a 0600 sidecar holding the owner
# pid and its start time ("<pid><TAB><start>"). The owner is NZ_SESSION_PID,
# else the parent of nz. Refuses on failed Ledger safety checks.
nz_session_record() {
  nz_ledger_init || return 1
  local file pid start
  file="$(nz_session_path)" || return 1
  pid="${NZ_SESSION_PID:-$PPID}"
  if [[ ! "$pid" =~ ^[0-9]+$ ]] || ! start="$(nz_proc_start_time "$pid")"; then
    printf 'nz: cannot read the session owner (pid %s); session not recorded as live\n' "$pid" >&2
    return 1
  fi
  if [[ -e "$file" || -L "$file" ]]; then
    nz_ledger_check_path "$file" "session file" || return 1
  fi
  (umask 077; printf '%s\t%s\n' "$pid" "$start" > "$file") || return 1
  chmod 0600 "$file"
}

# Print one word for a session id: "alive", "dead" (sidecar present, owner gone
# or its start time changed, so the pid was reused), "unknown" (no sidecar:
# nothing proves the session ended, so it is never swept) or "unsafe"
# (sidecar fails the ownership checks: do not touch the session).
nz_session_state() {
  local file pid start cur
  file="$(nz_session_path "$1")" || { printf 'unsafe\n'; return 0; }
  if [[ ! -e "$file" && ! -L "$file" ]]; then
    printf 'unknown\n'
    return 0
  fi
  if ! nz_ledger_check_path "$file" "session file" >&2; then
    printf 'unsafe\n'
    return 0
  fi
  IFS=$'\t' read -r pid start < "$file"
  if [[ "$pid" =~ ^[0-9]+$ ]] && cur="$(nz_proc_start_time "$pid")" && [[ "$cur" == "$start" ]]; then
    printf 'alive\n'
  else
    printf 'dead\n'
  fi
}
