#!/usr/bin/env bats

# validate-manifests: every plugin has a manifest per host that agrees with the
# Claude one, names a hooks file that exists, and no plugin holds a symlink.
# A stub `claude` on PATH stands in for Claude Code's own validator.

VALIDATE="$BATS_TEST_DIRNAME/../validate-manifests"

setup() {
  ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-test-XXXXXX")"
  mkdir -p "$ROOT/bin" "$ROOT/.claude-plugin"
  printf '#!/bin/sh\nexit 0\n' > "$ROOT/bin/claude"
  chmod +x "$ROOT/bin/claude"
  PATH="$ROOT/bin:$PATH"
  printf '{ "name": "m", "plugins": [ { "name": "alpha", "source": "./plugins/alpha" } ] }\n' > "$ROOT/.claude-plugin/marketplace.json"
  make_plugin alpha
}

teardown() {
  rm -rf "$ROOT"
}

# write <path under plugins/alpha> <content>
write() {
  mkdir -p "$(dirname "$ROOT/plugins/alpha/$1")"
  printf '%s\n' "$2" > "$ROOT/plugins/alpha/$1"
}

make_plugin() {
  write .claude-plugin/plugin.json '{ "name": "alpha", "version": "0.1.0", "description": "Beta: A" }'
  write .codex-plugin/plugin.json '{ "name": "alpha", "version": "0.1.0", "description": "Beta: A", "hooks": "./hooks/codex.json" }'
  write .github/plugin/plugin.json '{ "name": "alpha", "version": "0.1.0", "description": "Beta: A", "hooks": "./hooks/copilot.json" }'
  write hooks/codex.json '{ "hooks": {} }'
  write hooks/copilot.json '{ "version": 1, "hooks": {} }'
}

@test "a plugin with agreeing host manifests passes" {
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 0 ]
}

@test "a missing host manifest fails and names it" {
  rm "$ROOT/plugins/alpha/.codex-plugin/plugin.json"
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha: no .codex-plugin/plugin.json"* ]] || false
}

@test "a host manifest whose version or description differs fails" {
  write .github/plugin/plugin.json '{ "name": "alpha", "version": "0.2.0", "description": "A", "hooks": "./hooks/copilot.json" }'
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *'.github/plugin/plugin.json has version "0.2.0", .claude-plugin/plugin.json has "0.1.0"'* ]] || false
  [[ "$output" == *'.github/plugin/plugin.json has description "A"'* ]] || false
}

@test "a host manifest that lacks a name or version fails, even when the Claude one lacks it too" {
  write .claude-plugin/plugin.json '{ "description": "Beta: A" }'
  write .codex-plugin/plugin.json '{ "description": "Beta: A", "hooks": "./hooks/codex.json" }'
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *".codex-plugin/plugin.json: no name"* ]] || false
  [[ "$output" == *".codex-plugin/plugin.json: no version"* ]] || false
}

@test "a host manifest that is not valid JSON fails" {
  write .codex-plugin/plugin.json '{ "name": "alpha", }'
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *".codex-plugin/plugin.json: not valid JSON"* ]] || false
}

@test "a hooks file that does not exist or is not JSON fails" {
  rm "$ROOT/plugins/alpha/hooks/codex.json"
  write hooks/copilot.json '{ nope'
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"names ./hooks/codex.json, which does not exist"* ]] || false
  [[ "$output" == *"hooks/copilot.json: not valid JSON"* ]] || false
}

@test "a hooks path outside the plugin fails" {
  write .codex-plugin/plugin.json '{ "name": "alpha", "version": "0.1.0", "description": "Beta: A", "hooks": "./../other.json" }'
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *'"hooks" must be a ./ path inside the plugin'* ]] || false
}

@test "a symlink inside a plugin fails" {
  ln -s ../hooks/codex.json "$ROOT/plugins/alpha/hooks/link.json"
  run "$VALIDATE" "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"symlinks in plugins/"* ]] || false
  [[ "$output" == *"plugins/alpha/hooks/link.json"* ]] || false
}

@test "this repo's host manifests pass" {
  run "$VALIDATE" "$BATS_TEST_DIRNAME/../.."
  [ "$status" -eq 0 ]
}
