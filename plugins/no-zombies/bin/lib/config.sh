#!/usr/bin/env bash

# User override for no-zombies prevention rules. Sourced by bin/nz.
# Only the user's own settings can allow a rule: the NZ_ALLOW environment
# variable and the user config file. Nothing under the current directory or
# the project is ever read.

# Print the path of the user config file.
nz_config_file() {
  printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/no-zombies/config"
}

# Succeed when <rule> is allowed by NZ_ALLOW (comma or space separated) or by
# an "allow <rule>" line in the user config file.
nz_rule_allowed() {
  local rule="$1"
  local item cfg line verb name extra
  for item in $(printf '%s' "${NZ_ALLOW:-}" | tr ',' ' '); do
    [[ "$item" == "$rule" ]] && return 0
  done
  cfg="$(nz_config_file)"
  if [[ -f "$cfg" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%%#*}"
      read -r verb name extra <<< "$line"
      if [[ "$verb" == "allow" && "$name" == "$rule" && -z "$extra" ]]; then
        return 0
      fi
    done < "$cfg"
  fi
  return 1
}
