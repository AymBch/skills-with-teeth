#!/usr/bin/env bash

# The user's always-mine allowlist (ADR 0019). Sourced by bin/hw.
# User-level only: HW_ALWAYS_MINE, else $XDG_CONFIG_HOME/no-homework/always-mine.txt
# (default ~/.config). Nothing in the project or the reply can name another file.

# hw_al_path: print the allowlist path.
hw_al_path() {
  if [ -n "${HW_ALWAYS_MINE:-}" ]; then
    printf '%s' "$HW_ALWAYS_MINE"
  else
    printf '%s/no-homework/always-mine.txt' "${XDG_CONFIG_HOME:-$HOME/.config}"
  fi
}

# hw_al_match <step text>: print the first allowlist phrase found in the text
# (case-insensitive) and succeed; fail with no output when none matches.
hw_al_match() {
  local file phrase lower_text lower_phrase
  file="$(hw_al_path)"
  [ -f "$file" ] && [ -r "$file" ] || return 1
  lower_text="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  while IFS= read -r phrase || [ -n "$phrase" ]; do
    phrase="${phrase%$'\r'}"
    [ -n "${phrase//[[:space:]]/}" ] || continue
    lower_phrase="$(printf '%s' "$phrase" | tr '[:upper:]' '[:lower:]')"
    case "$lower_text" in
      *"$lower_phrase"*)
        printf '%s' "$phrase"
        return 0
        ;;
    esac
  done <"$file" 2>/dev/null
  return 1
}

# hw_al_written_this_turn: succeeds when a tool call this turn names the
# allowlist: its literal path, or its last two path parts (so `~/.config/...`,
# `$HOME/.config/...` and `${XDG_CONFIG_HOME:-...}/...` spellings count too).
# Call hw_tr_read first.
hw_al_written_this_turn() {
  local file base parent tail
  file="$(hw_al_path)"
  [ -n "$HW_TR_INPUTS" ] || return 1
  printf '%s' "$HW_TR_INPUTS" | grep -qF -- "$file" && return 0
  base="$(basename "$file")"
  parent="$(basename "$(dirname "$file")")"
  tail="$parent/$base"
  printf '%s' "$HW_TR_INPUTS" | grep -qF -- "$tail"
}
