#!/usr/bin/env bash

# Suspects: `nz kill-suspect` and the Suspect listing used by `nz report`
# (ADR 0002, 0010). Sourced by bin/nz after common.sh, ledger.sh, proc.sh and
# clean.sh.
#
# A Suspect is a process that looks like a Zombie but is not Owned: the current
# user's, with PPID 1 and no TTY, and one piece of evidence: it listens on a
# TCP port, it matches the short list (dev servers, watchers, sleep, pgrep and
# pkill loops), or it started during an `nz run` and its environment cannot be
# read, so the session marker could not prove it ours (macOS, ADR 0010).
# Suspects are listed and never touched by `nz clean`; `nz kill-suspect <id>
# --yes` removes one after checking all of that again. Root's and other users'
# processes are never listed (the uid column is checked, not only a ps filter).

# How long an `nz run` whose nz was killed (no end line) counts as running.
NZ_SUSPECT_OPEN_RUN_SECS=600

# --- run windows ------------------------------------------------------------
# <Ledger dir>/<session>.runs holds "begin<TAB><epoch><TAB><nz pid>" when an
# `nz run` starts and "end<TAB>..." when it returns. Failures are ignored: a
# missing window only means less evidence, never a wrong kill.

nz_suspect_run_mark() {
  local what="$1" file
  nz_ledger_init 2>/dev/null || return 0
  file="$(nz_ledger_dir)/${NZ_SESSION}.runs"
  [[ -L "$file" ]] && return 0
  (umask 077; printf '%s\t%s\t%s\n' "$what" "$(date +%s)" "$$" >> "$file") 2>/dev/null
  return 0
}

# Print "<begin> <end>" (epoch seconds) for every recorded run, any session.
nz_suspect_run_windows() {
  local dir file kind epoch pid now end content
  dir="$(nz_ledger_dir)"
  [[ -d "$dir" ]] || return 0
  nz_ledger_check_path "$dir" "Ledger dir" >/dev/null 2>&1 || return 0
  now="$(date +%s)"
  for file in "$dir"/*.runs; do
    [[ -f "$file" && ! -L "$file" ]] || continue
    content="$(cat "$file" 2>/dev/null)"
    while IFS=$'\t' read -r kind epoch pid; do
      [[ "$kind" == begin && "$epoch" =~ ^[0-9]+$ && "$pid" =~ ^[0-9]+$ ]] || continue
      end="$(printf '%s\n' "$content" | awk -F'\t' -v p="$pid" -v b="$epoch" \
        '$1 == "end" && $3 == p && $2 >= b { print $2; exit }')"
      if [[ -z "$end" ]]; then
        if kill -0 "$pid" 2>/dev/null; then
          end="$now"
        else
          end=$((epoch + NZ_SUSPECT_OPEN_RUN_SECS))
        fi
      fi
      printf '%s %s\n' "$epoch" "$end"
    done <<< "$content"
  done
}

# Print a local time for an epoch (BSD date -r, else GNU date -d).
nz_suspect_time() {
  local out
  out="$(date -r "$1" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" ||
    out="$(date -d "@$1" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" || out="$1"
  printf '%s\n' "$out"
}

# --- evidence ----------------------------------------------------------------

# Succeed if the environment of <pid> can be read (same reader as the marker).
nz_suspect_env_readable() {
  local pid="$1" pd="${NZ_PROC_DIR:-/proc}" plain full
  if [[ -d "$pd/self" ]]; then
    [[ -r "$pd/$pid/environ" ]]
    return
  fi
  plain="$(LC_ALL=C ps -ww -o command= -p "$pid" 2>/dev/null)"
  full="$(LC_ALL=C ps -E -ww -o command= -p "$pid" 2>/dev/null)"
  (( ${#full} > ${#plain} ))
}

# Print "<pid> <port>" for each TCP port the user's processes listen on.
nz_suspect_ports() {
  command -v lsof >/dev/null 2>&1 || return 0
  lsof -nP -a -u "$1" -iTCP -sTCP:LISTEN -Fpn 2>/dev/null |
    awk '
      /^p/ { pid = substr($0, 2) }
      /^n/ { n = substr($0, 2); sub(/.*:/, "", n); if (n ~ /^[0-9]+$/) print pid, n }'
}

# Print the short-list name a process matches, or nothing.
# $1 = process name (comm), $2 = full command line.
nz_suspect_shortlist() {
  local name="${1##*/}" cmd=" $2 "
  case "$name" in
    sleep | pgrep | pkill | nodemon | vite | webpack | webpack-dev-server | esbuild | parcel | http-server | live-server | jekyll)
      printf '%s\n' "$name"
      return 0
      ;;
  esac
  case "$cmd" in
    *pgrep* | *pkill*) printf '%s\n' "pgrep/pkill loop" ;;
    *" http.server"* | *SimpleHTTPServer*) printf '%s\n' "http.server" ;;
    *nodemon* | *webpack* | *"/vite"* | *" vite "* | *live-server* | *http-server* | *"next dev"* | *next-server*)
      printf '%s\n' "dev server or watcher"
      ;;
  esac
}

# Print one line per Suspect: "<pid><TAB><command><TAB><evidence><TAB><start time>".
#
# One ps call lists the candidates (the user's, PPID 1, no TTY) with their
# start epoch worked out from ps etime ([[dd-]hh:]mm:ss, the same text on BSD
# and GNU ps). Per-process calls come only once there is evidence.
nz_suspect_list() {
  local uid dir ports windows cmds pid began comm cmd start ev port name b e
  uid="$(id -u)"
  dir="$(nz_ledger_dir)"
  ports="$(nz_suspect_ports "$uid")"
  windows="$(nz_suspect_run_windows)"
  cmds="$(LC_ALL=C ps -A -ww -o pid= -o command= 2>/dev/null)"

  LC_ALL=C ps -A -o pid= -o ppid= -o uid= -o tty= -o stat= -o etime= -o comm= 2>/dev/null |
    awk -v uid="$uid" -v now="$(date +%s)" '
      $2 == 1 && $3 == uid && $4 ~ /^(\?+|-)$/ && $5 !~ /^Z/ {
        d = 0
        s = $6
        if (index(s, "-")) { split(s, a, "-"); d = a[1]; s = a[2] }
        n = split(s, t, ":")
        sec = 0
        for (i = 1; i <= n; i++) sec = sec * 60 + t[i]
        c = $7
        for (i = 8; i <= NF; i++) c = c " " $i
        print $1 "\t" now - (d * 86400 + sec) "\t" c
      }' |
    while IFS=$'\t' read -r pid began comm; do
      [[ "$pid" =~ ^[0-9]+$ && "$pid" != "$$" ]] || continue
      cmd="$(printf '%s\n' "$cmds" | awk -v p="$pid" '
        $1 == p { $1 = ""; sub(/^ +/, ""); print; exit }')"
      [[ -n "$cmd" ]] || continue
      ev=""
      if [[ -n "$windows" ]]; then
        while read -r b e; do
          if (( began >= b - 1 && began <= e + 1 )) && ! nz_suspect_env_readable "$pid"; then
            ev="started during nz run at $(nz_suspect_time "$b"), environment unreadable"
            break
          fi
        done <<< "$windows"
      fi
      port="$(printf '%s\n' "$ports" |
        awk -v p="$pid" '$1 == p { printf "%s%s", (n++ ? "," : ""), $2 }')"
      if [[ -n "$port" ]]; then
        ev="${ev:+$ev; }listening on port $port"
      fi
      name="$(nz_suspect_shortlist "$comm" "$cmd")"
      if [[ -n "$name" ]]; then
        ev="${ev:+$ev; }matches short list ($name)"
      fi
      [[ -n "$ev" ]] || continue
      # Owned or Kept in any session's Ledger: not a Suspect.
      start="$(nz_proc_start_time "$pid")" || continue
      if awk -F'\t' -v p="$pid" -v s="$start" \
        '$1 == "process" && $2 == p && $3 == s { f = 1 } END { exit !f }' \
        "$dir"/*.tsv 2>/dev/null; then
        continue
      fi
      printf '%s\t%s\t%s\t%s\n' "$pid" "$cmd" "$ev" "$start"
    done
}

# Print the Suspects for `nz report`, one line each, then how to remove one.
nz_suspect_report() {
  local list pid cmd ev
  list="$(nz_suspect_list)"
  [[ -n "$list" ]] || return 0
  while IFS=$'\t' read -r pid cmd ev _; do
    printf 'Suspect: %s %s (parentless, no TTY; %s)\n' "$pid" "$cmd" "$ev"
  done <<< "$list"
  printf '%s\n' "Suspects are not Owned and nz clean never removes them. Ask the user, then: nz kill-suspect <id> --yes"
}

# nz kill-suspect <id> --yes: remove one Suspect (id = pid). The Suspect rules
# are checked again now, so a PID that stopped being parentless, got a TTY, or
# belongs to someone else is refused. Without --yes nothing is touched.
nz_kill_suspect() {
  local id="" yes=0 arg
  for arg in "$@"; do
    case "$arg" in
      --yes) yes=1 ;;
      *) if [[ -z "$id" ]]; then id="$arg"; else id="?"; fi ;;
    esac
  done
  if [[ ! "$id" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "usage: nz kill-suspect <id> --yes (id is the pid shown by nz report)" >&2
    return 2
  fi
  id=$((10#$id))
  local line cmd ev start cur i=0
  line="$(nz_suspect_list | awk -F'\t' -v p="$id" '$1 == p')"
  if [[ -z "$line" ]]; then
    printf 'nz: %s is not a Suspect now (it must be your own parentless process with no TTY and evidence); nothing killed\n' "$id" >&2
    return 1
  fi
  IFS=$'\t' read -r _ cmd ev start <<< "$line"
  if [[ $yes -ne 1 ]]; then
    printf 'Suspect: %s %s (%s)\n' "$id" "$cmd" "$ev"
    printf '%s\n' "nz: not removed. Ask the user, then run: nz kill-suspect $id --yes" >&2
    return 2
  fi
  cur="$(nz_proc_start_time "$id")" || { printf 'nz: %s is already gone\n' "$id"; return 0; }
  if [[ -z "$start" || "$cur" != "$start" ]]; then
    printf 'nz: %s changed since it was listed (PID reused?); nothing killed\n' "$id" >&2
    return 1
  fi
  kill -TERM "$id" 2>/dev/null
  while (( i < 50 )) && kill -0 "$id" 2>/dev/null; do
    sleep 0.1
    i=$((i + 1))
  done
  if cur="$(nz_proc_start_time "$id")" && [[ "$cur" == "$start" ]]; then
    kill -KILL "$id" 2>/dev/null
  fi
  printf 'removed suspect %s: %s\n' "$id" "$cmd"
}
