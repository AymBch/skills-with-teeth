#!/usr/bin/env bash

# Common helpers for the no-zombies `nz` CLI. Sourced by bin/nz.

# Print the only supported usage and exit with status 2.
nz_usage() {
  printf '%s\n' "usage: nz doctor | run -- <cmd> | check -- <cmd> | clean | keep <id> <reason> | release <id> | report [--quiet] | kill-suspect <id> --yes | sweep | mode | fail <reason>" >&2
  exit 2
}

# Print the resolved path of a tool, or the literal word "absent".
nz_tool_path() {
  local tool="$1"
  local path
  if path="$(command -v "$tool")"; then
    printf '%s\n' "$path"
  else
    printf '%s\n' "absent"
  fi
}

# Print the Ledger directory under the user's XDG state dir.
nz_ledger_dir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/no-zombies"
}

# Print the doctor report: bash version, tool paths, Ledger directory, and
# which host's hooks ran last.
nz_doctor() {
  printf 'bash: %s\n' "${BASH_VERSION:-}"
  printf 'ps: %s\n' "$(nz_tool_path ps)"
  printf 'lsof: %s\n' "$(nz_tool_path lsof)"
  printf 'kill: %s\n' "$(nz_tool_path kill)"
  printf 'docker: %s\n' "$(nz_tool_path docker)"
  printf 'ledger dir: %s\n' "$(nz_ledger_dir)"
  nz_doctor_hooks
}

# Note that a host's hooks just ran: one "<host><TAB><epoch>" line per host in
# <Ledger dir>/hooks.tsv. bin/nz calls it when a hook adapter sets NZ_HOST.
# Never fails and never writes in a Ledger dir that fails the safety checks.
nz_hooks_seen() {
  local host="$1" dir file rest
  dir="$(nz_ledger_dir)"
  if [[ ! -d "$dir" ]]; then
    (umask 077; mkdir -p "$dir") 2>/dev/null || return 0
  fi
  nz_ledger_check_path "$dir" "Ledger dir" >/dev/null 2>&1 || return 0
  file="$dir/hooks.tsv"
  [[ -L "$file" ]] && return 0
  rest="$(awk -F '\t' -v h="$host" '$1 != h' "$file" 2>/dev/null)"
  (umask 077; { [[ -z "$rest" ]] || printf '%s\n' "$rest"; printf '%s\t%s\n' "$host" "$(date +%s)"; } > "$file.$$" && mv -f "$file.$$" "$file") 2>/dev/null
  return 0
}

# Print when each host's hooks last ran, newest first, and what a host needs.
nz_doctor_hooks() {
  local file
  file="$(nz_ledger_dir)/hooks.tsv"
  if [[ ! -s "$file" || -L "$file" ]]; then
    printf 'hooks: none seen yet; they run when you next send the agent a message\n'
    printf 'hooks: on Codex, trust them first in /hooks\n'
    return 0
  fi
  LC_ALL=C sort -t "$(printf '\t')" -k2,2nr "$file" | LC_ALL=C awk -F '\t' -v now="$(date +%s)" '
    $1 ~ /^(claude|codex|copilot)$/ && $2 ~ /^[0-9]+$/ {
      age = now - $2
      if (age < 0) age = 0
      if (age < 120) a = age " s"
      else if (age < 7200) a = int(age / 60) " min"
      else if (age < 172800) a = int(age / 3600) " h"
      else a = int(age / 86400) " d"
      printf "hooks: %s, last ran %s ago\n", $1, a
      if ($1 == "copilot") copilot = 1
      if ($1 == "codex") codex = 1
    }
    END {
      if (codex) {
        print "codex: each plugin update turns the hooks off until you trust them again in /hooks"
        print "codex: commands are checked but not recorded; what the agent leaves running shows as a Suspect in nz report"
        print "codex: NZ_ALLOW from your shell does not reach the hooks; allow a rule in ~/.config/no-zombies/config"
      }
      if (copilot) print "copilot: the end-of-turn report is not shown there; run nz report to see it"
    }'
}
