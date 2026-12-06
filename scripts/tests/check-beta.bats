#!/usr/bin/env bats

# check-beta enforces the Beta rule: a plugin below 1.0.0 is Beta, so its
# description in plugin.json and in marketplace.json starts with "Beta: ";
# a plugin at 1.0.0 or later has no such prefix. Tests run on a fixture repo.

CHECK="$BATS_TEST_DIRNAME/../check-beta"

setup() {
  ROOT="$(mktemp -d "${TMPDIR:-/tmp}/beta-test-XXXXXX")"
  mkdir -p "$ROOT/.claude-plugin"
  MARKET_ENTRIES=""
}

teardown() {
  rm -rf "$ROOT"
}

# add_plugin <name> <version> <plugin.json description> [marketplace description]
add_plugin() {
  local market="${4:-$3}"
  mkdir -p "$ROOT/plugins/$1/.claude-plugin"
  printf '{\n  "name": "%s",\n  "version": "%s",\n  "description": "%s"\n}\n' "$1" "$2" "$3" > "$ROOT/plugins/$1/.claude-plugin/plugin.json"
  [[ -z "$MARKET_ENTRIES" ]] || MARKET_ENTRIES="$MARKET_ENTRIES,"
  MARKET_ENTRIES="$MARKET_ENTRIES
    {
      \"name\": \"$1\",
      \"source\": \"./plugins/$1\",
      \"description\": \"$market\"
    }"
  printf '{\n  "name": "m",\n  "description": "Marketplace",\n  "plugins": [%s\n  ]\n}\n' "$MARKET_ENTRIES" > "$ROOT/.claude-plugin/marketplace.json"
}

@test "a 0.x plugin labelled Beta in both manifests passes" {
  add_plugin alpha 0.3.0 "Beta: Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 0 ]
}

@test "a 1.x plugin without the Beta label passes" {
  add_plugin alpha 1.0.0 "Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 0 ]
}

@test "a 0.x plugin without the Beta label fails and says how to fix it" {
  add_plugin alpha 0.3.0 "Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: version 0.3.0 is Beta; start the .claude-plugin/plugin.json description with \"Beta: \""* ]] || false
}

@test "a 1.x plugin still labelled Beta fails" {
  add_plugin alpha 1.2.0 "Beta: Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: version 1.2.0 is stable; remove \"Beta: \" from the .claude-plugin/plugin.json description"* ]] || false
}

@test "the marketplace description is checked too" {
  add_plugin alpha 0.3.0 "Beta: Does a thing" "Does a thing"
  add_plugin beta 0.1.0 "Beta: Other"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: version 0.3.0 is Beta; start the marketplace.json description with \"Beta: \""* ]] || false
  [[ "$output" != *"beta:"* ]] || false
}

@test "a plugin missing from marketplace.json fails" {
  add_plugin alpha 0.3.0 "Beta: Does a thing"
  mkdir -p "$ROOT/plugins/ghost/.claude-plugin"
  printf '{\n  "name": "ghost",\n  "version": "0.1.0",\n  "description": "Beta: Boo"\n}\n' > "$ROOT/plugins/ghost/.claude-plugin/plugin.json"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ghost: not listed in marketplace.json"* ]] || false
}

@test "this repo's plugins follow the Beta rule" {
  run "$CHECK" "$BATS_TEST_DIRNAME/../.."
  [ "$status" -eq 0 ]
}

# add_host_manifest <plugin> <relative path> <version> <description>
add_host_manifest() {
  mkdir -p "$ROOT/plugins/$1/$(dirname "$2")"
  printf '{\n  "name": "%s",\n  "version": "%s",\n  "description": "%s"\n}\n' "$1" "$3" "$4" > "$ROOT/plugins/$1/$2"
}

@test "a 0.x plugin whose Codex manifest lacks the Beta label fails" {
  add_plugin alpha 0.3.0 "Beta: Does a thing"
  add_host_manifest alpha .codex-plugin/plugin.json 0.3.0 "Does a thing"
  add_host_manifest alpha .github/plugin/plugin.json 0.3.0 "Beta: Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"start the .codex-plugin/plugin.json description"* ]] || false
  [[ "$output" != *".github/plugin"* ]] || false
}

@test "a 1.x plugin whose Copilot manifest keeps the Beta label fails" {
  add_plugin alpha 1.0.0 "Does a thing"
  add_host_manifest alpha .github/plugin/plugin.json 1.0.0 "Beta: Does a thing"
  run "$CHECK" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"remove \"Beta: \" from the .github/plugin/plugin.json description"* ]] || false
}
