#!/usr/bin/env bats

# sync-plugin-versions copies each plugin's package.json version (written by
# Changesets) into its .claude-plugin/plugin.json. Tests run on a fixture repo
# in a per-test temp dir.

SYNC="$BATS_TEST_DIRNAME/../sync-plugin-versions"

setup() {
  ROOT="$(mktemp -d "${TMPDIR:-/tmp}/sync-test-XXXXXX")"
}

teardown() {
  rm -rf "$ROOT"
}

# make_plugin <name> <package version> <plugin.json version>
make_plugin() {
  mkdir -p "$ROOT/plugins/$1/.claude-plugin"
  printf '{\n  "name": "%s",\n  "version": "%s",\n  "private": true\n}\n' "$1" "$2" > "$ROOT/plugins/$1/package.json"
  printf '{\n  "name": "%s",\n  "version": "%s",\n  "description": "Beta: a version: 9.9.9 lookalike",\n  "license": "MIT"\n}\n' "$1" "$3" > "$ROOT/plugins/$1/.claude-plugin/plugin.json"
}

@test "sync writes the package version into plugin.json and changes nothing else" {
  make_plugin alpha 0.2.0 0.1.0
  cp "$ROOT/plugins/alpha/.claude-plugin/plugin.json" "$ROOT/before.json"
  run "$SYNC" "$ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"alpha 0.1.0 -> 0.2.0"* ]] || false
  grep -q '"version": "0.2.0"' "$ROOT/plugins/alpha/.claude-plugin/plugin.json" || false
  run diff "$ROOT/before.json" "$ROOT/plugins/alpha/.claude-plugin/plugin.json"
  [ "$(printf '%s\n' "$output" | grep -c '^[<>]')" -eq 2 ]
}

@test "sync leaves a matching plugin.json byte-identical" {
  make_plugin alpha 0.1.0 0.1.0
  cp "$ROOT/plugins/alpha/.claude-plugin/plugin.json" "$ROOT/before.json"
  run "$SYNC" "$ROOT"
  [ "$status" -eq 0 ]
  cmp "$ROOT/before.json" "$ROOT/plugins/alpha/.claude-plugin/plugin.json"
}

@test "check fails on a mismatch, names the plugin and writes nothing" {
  make_plugin alpha 0.1.0 0.1.0
  make_plugin beta 1.0.0 0.3.0
  run "$SYNC" --check "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"beta: .claude-plugin/plugin.json has 0.3.0, package.json has 1.0.0"* ]] || false
  [[ "$output" != *"alpha"* ]] || false
  grep -q '"version": "0.3.0"' "$ROOT/plugins/beta/.claude-plugin/plugin.json" || false
}

@test "check passes when every plugin matches" {
  make_plugin alpha 0.1.0 0.1.0
  make_plugin beta 1.2.3 1.2.3
  run "$SYNC" --check "$ROOT"
  [ "$status" -eq 0 ]
}

@test "a plugin without a package.json is an error" {
  make_plugin alpha 0.1.0 0.1.0
  rm "$ROOT/plugins/alpha/package.json"
  run "$SYNC" --check "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: no package.json"* ]] || false
}

@test "this repo's plugins are in sync" {
  run "$SYNC" --check "$BATS_TEST_DIRNAME/../.."
  [ "$status" -eq 0 ]
}

# add_host_manifest <plugin> <relative path> <version>
add_host_manifest() {
  mkdir -p "$ROOT/plugins/$1/$(dirname "$2")"
  printf '{\n  "name": "%s",\n  "version": "%s",\n  "hooks": "./hooks/x.json"\n}\n' "$1" "$3" > "$ROOT/plugins/$1/$2"
}

@test "sync writes the version into the Codex and Copilot manifests too" {
  make_plugin alpha 0.2.0 0.1.0
  add_host_manifest alpha .codex-plugin/plugin.json 0.1.0
  add_host_manifest alpha .github/plugin/plugin.json 0.1.0
  run "$SYNC" "$ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"alpha 0.1.0 -> 0.2.0 (.codex-plugin/plugin.json)"* ]] || false
  [[ "$output" == *"alpha 0.1.0 -> 0.2.0 (.github/plugin/plugin.json)"* ]] || false
  grep -q '"version": "0.2.0"' "$ROOT/plugins/alpha/.codex-plugin/plugin.json" || false
  grep -q '"version": "0.2.0"' "$ROOT/plugins/alpha/.github/plugin/plugin.json" || false
  grep -q '"hooks": "./hooks/x.json"' "$ROOT/plugins/alpha/.codex-plugin/plugin.json" || false
}

@test "check names a host manifest that is out of sync" {
  make_plugin alpha 0.1.0 0.1.0
  add_host_manifest alpha .github/plugin/plugin.json 0.0.9
  run "$SYNC" --check "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: .github/plugin/plugin.json has 0.0.9, package.json has 0.1.0"* ]] || false
  [[ "$output" != *".claude-plugin"* ]] || false
}
