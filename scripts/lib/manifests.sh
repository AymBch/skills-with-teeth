# Shared by the manifest scripts (sourced, not run). Each agent host reads its
# own plugin manifest before the Claude one (ADR 0016), so a plugin has one
# manifest per host, each relative to plugins/<name>/. Claude's comes first.
# shellcheck shell=bash

# shellcheck disable=SC2034  # reason: read by the scripts that source this file
HOST_MANIFESTS=".claude-plugin/plugin.json .codex-plugin/plugin.json .github/plugin/plugin.json"

# Print the value of the first "<key>" string in a JSON file: read_key <file> <key>
read_key() {
  sed -n "s/^[[:space:]]*\"$2\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$1" | head -n 1
}
