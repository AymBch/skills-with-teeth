#!/usr/bin/env bash

# Socket health for `nz report`. Sourced by bin/nz. Report only: nothing is
# ever blocked on socket counts.
#
# Sources: `ss -tan` or `netstat -an` for the state counts, `lsof` for the top
# processes. NZ_NETSTAT_FILE and NZ_LSOF_FILE replace them with recorded
# output (tests). Both BSD netstat (ESTABLISHED, TIME_WAIT) and ss (ESTAB,
# TIME-WAIT) spellings are read.

nz_sockets_source() {
  if [[ -n "${NZ_NETSTAT_FILE:-}" ]]; then
    cat "$NZ_NETSTAT_FILE" 2>/dev/null
  elif command -v ss >/dev/null 2>&1; then
    ss -tan 2>/dev/null
  elif command -v netstat >/dev/null 2>&1; then
    netstat -an 2>/dev/null
  else
    return 1
  fi
}

# Print "<time_wait> <established>" parsed from socket-table text on stdin.
nz_sockets_parse() {
  awk '
    { for (i = 1; i <= NF; i++) {
        if ($i == "TIME_WAIT" || $i == "TIME-WAIT") tw++
        else if ($i == "ESTABLISHED" || $i == "ESTAB") est++
      } }
    END { printf "%d %d\n", tw, est }'
}

# Print up to three "<count> <command> (pid <pid>)" lines, most sockets first,
# from lsof output on stdin (COMMAND PID ... columns, header first).
nz_sockets_top_parse() {
  awk 'NR > 1 && $2 ~ /^[0-9]+$/ { c[$1 " (pid " $2 ")"]++ }
    END { for (k in c) printf "%d %s\n", c[k], k }' |
    sort -rn | head -n 3
}

nz_sockets_top() {
  if [[ -n "${NZ_LSOF_FILE:-}" ]]; then
    nz_sockets_top_parse < "$NZ_LSOF_FILE"
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP 2>/dev/null | nz_sockets_top_parse
  fi
}

# Print the limit (TIME_WAIT + ESTABLISHED) past which --quiet speaks up:
# NZ_SOCKET_LIMIT, else a "socket-limit <n>" line in the user config, else 5000.
nz_sockets_limit() {
  local n="${NZ_SOCKET_LIMIT:-}" cfg line verb val
  if [[ -z "$n" ]]; then
    cfg="$(nz_config_file)"
    if [[ -f "$cfg" ]]; then
      while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        read -r verb val _ <<< "$line"
        [[ "$verb" == socket-limit ]] && n="$val"
      done < "$cfg"
    fi
  fi
  [[ "$n" =~ ^[0-9]+$ ]] || n=5000
  printf '%s\n' "$n"
}

# Sets NZ_SOCK_TW and NZ_SOCK_EST. Fails when no socket table is readable.
nz_sockets_counts() {
  local out
  out="$(nz_sockets_source)" || return 1
  read -r NZ_SOCK_TW NZ_SOCK_EST <<< "$(printf '%s\n' "$out" | nz_sockets_parse)"
}

# Succeed when TIME_WAIT + ESTABLISHED (already set) is past the limit.
nz_sockets_over_limit() {
  (( NZ_SOCK_TW + NZ_SOCK_EST > $(nz_sockets_limit) ))
}

# Full-report text: counts line plus the top processes.
nz_sockets_report() {
  printf 'Sockets: %s TIME_WAIT, %s ESTABLISHED\n' "$NZ_SOCK_TW" "$NZ_SOCK_EST"
  local top line
  top="$(nz_sockets_top)"
  [[ -n "$top" ]] || return 0
  while IFS= read -r line; do
    printf 'Sockets top: %s\n' "$line"
  done <<< "$top"
}
