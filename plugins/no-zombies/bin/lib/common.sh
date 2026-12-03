#!/usr/bin/env bash

# Common helpers for the no-zombies `nz` CLI. Sourced by bin/nz.

# Print the only supported usage and exit with status 2.
nz_usage() {
  printf '%s\n' "usage: nz doctor | run -- <cmd> | check -- <cmd> | clean | keep <id> <reason> | release <id> | report [--quiet] | kill-suspect <id> --yes | sweep" >&2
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

# Print the doctor report: bash version, tool paths, Ledger directory.
nz_doctor() {
  printf 'bash: %s\n' "${BASH_VERSION:-}"
  printf 'ps: %s\n' "$(nz_tool_path ps)"
  printf 'lsof: %s\n' "$(nz_tool_path lsof)"
  printf 'kill: %s\n' "$(nz_tool_path kill)"
  printf 'docker: %s\n' "$(nz_tool_path docker)"
  printf 'ledger dir: %s\n' "$(nz_ledger_dir)"
}
