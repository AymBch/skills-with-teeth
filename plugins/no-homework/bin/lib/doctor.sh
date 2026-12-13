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

# hw_hooks_line HOST: print whether the plugin's hooks file for HOST exists
# and names stop.sh.
hw_hooks_line() {
  local host="$1" file
  case "$host" in
    claude) file="hooks.json" ;;
    *) file="$host.json" ;;
  esac
  file="$HW_BIN_DIR/../hooks/$file"
  if [ ! -f "$file" ]; then
    printf 'hooks (%s): missing\n' "$host"
  elif grep -q 'stop\.sh' "$file"; then
    printf 'hooks (%s): present, runs stop.sh\n' "$host"
  else
    printf 'hooks (%s): missing, does not name stop.sh\n' "$host"
  fi
}

# hw_config_line HOST: print what the host's own installed config says about
# this plugin, read from local files only (docs/hosts/). Claude Code: the
# plugin enabled in the user's settings. Codex and Copilot: the plugin's
# directory in the host's plugin store. A config that cannot be found is
# reported, never guessed at.
hw_config_line() {
  local host="$1" root file found="" d
  case "$host" in
    claude)
      file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
      if [ ! -f "$file" ]; then
        printf 'config (claude): not found, cannot verify\n'
      elif grep -Eq '"no-homework@[^"]*"[[:space:]]*:[[:space:]]*true' "$file"; then
        printf 'config (claude): plugin enabled in %s\n' "$file"
      else
        printf 'config (claude): plugin not enabled in %s\n' "$file"
      fi
      ;;
    codex | copilot)
      if [ "$host" = codex ]; then
        root="${CODEX_HOME:-$HOME/.codex}/plugins"
      else
        root="${COPILOT_HOME:-$HOME/.copilot}/installed-plugins"
      fi
      if [ ! -d "$root" ]; then
        printf 'config (%s): not found, cannot verify\n' "$host"
        return 0
      fi
      for d in "$root"/cache/*/no-homework/* "$root"/*/no-homework*; do
        if [ -d "$d" ]; then
          found="$d"
          break
        fi
      done
      if [ -n "$found" ]; then
        printf 'config (%s): plugin installed at %s\n' "$host" "$found"
      else
        printf 'config (%s): plugin not installed under %s\n' "$host" "$root"
      fi
      if [ "$host" = codex ]; then
        printf 'note (codex): hooks run only after you trust them in /hooks, and again after each plugin update\n'
      fi
      ;;
  esac
}

# Print the doctor report: bash version, Handoff log, state dir, PATH clash,
# and with a host (claude, codex or copilot) its hooks file and its own
# installed config.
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
  if [ -n "${1:-}" ]; then
    hw_hooks_line "$1"
    hw_config_line "$1"
  fi
}
