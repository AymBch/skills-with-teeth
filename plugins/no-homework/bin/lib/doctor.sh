#!/usr/bin/env bash

# `hw doctor`. Sourced by bin/hw.

# Print the physical absolute path of a file, resolving symlinks.
hw_resolve() {
  local f="$1" dir link
  while [ -L "$f" ]; do
    link="$(readlink "$f")"
    case "$link" in
      /*) f="$link" ;;
      *) f="$(dirname "$f")/$link" ;;
    esac
  done
  dir="$(cd "$(dirname "$f")" 2>/dev/null && pwd -P)" || return 1
  printf '%s/%s\n' "$dir" "$(basename "$f")"
}

# Print the first executable `hw` found by walking PATH in order.
hw_first_on_path() {
  local rest="${PATH:-}" entry
  while :; do
    entry="${rest%%:*}"
    [ -n "$entry" ] || entry="."
    if [ -f "$entry/hw" ] && [ -x "$entry/hw" ]; then
      printf '%s/hw\n' "$entry"
      return 0
    fi
    case "$rest" in
      *:*) rest="${rest#*:}" ;;
      *) return 1 ;;
    esac
  done
}

# Print whether the state dir is writable (an absent one is judged by the
# nearest existing parent, without creating anything).
hw_state_writable() {
  local dir
  dir="$(hw_state_dir)"
  while [ ! -d "$dir" ]; do
    dir="$(dirname "$dir")"
  done
  if [ -w "$dir" ] && [ -x "$dir" ]; then
    printf 'writable\n'
  else
    printf 'not writable\n'
  fi
}

# Print the doctor report: bash version, Handoff log, state dir, PATH clash.
hw_doctor() {
  local first first_real self_real
  printf 'bash: %s\n' "${BASH_VERSION:-}"
  printf 'handoff log: %s\n' "$(hw_log_path)"
  printf 'state dir: %s\n' "$(hw_state_writable)"
  printf 'now: %s\n' "$(hw_now)"
  if first="$(hw_first_on_path)"; then
    first_real="$(hw_resolve "$first")" || first_real="$first"
    self_real="$(hw_resolve "$HW_SELF")" || self_real="$HW_SELF"
    if [ "$first_real" != "$self_real" ]; then
      printf 'warning: another hw is first on PATH: %s\n' "$first"
      printf 'this hw: %s\n' "$HW_SELF"
    fi
  fi
}
