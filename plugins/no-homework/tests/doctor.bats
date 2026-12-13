#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
}

teardown() {
  teardown_state_dir
}

@test "hw doctor prints the Handoff log path" {
  run "$HW" doctor
  [ "$status" -eq 0 ]
  grep -q '^bash: ' <<< "$output"
  grep -Fx "handoff log: ${XDG_STATE_HOME}/no-homework/handoffs.tsv" <<< "$output"
  grep -Fx "state dir: writable" <<< "$output"
}

@test "hw doctor says when the state dir is not writable" {
  [ "$(id -u)" -ne 0 ] || skip "root can write anywhere"
  mkdir -p "$XDG_STATE_HOME/no-homework"
  chmod 500 "$XDG_STATE_HOME/no-homework"
  run "$HW" doctor
  [ "$status" -eq 0 ]
  grep -Fx "state dir: not writable" <<< "$output"
}

@test "hw doctor defaults the state dir under HOME when XDG_STATE_HOME is unset" {
  local home="$XDG_STATE_HOME/home"
  mkdir -p "$home"
  unset XDG_STATE_HOME
  HOME="$home" run "$HW" doctor
  [ "$status" -eq 0 ]
  grep -Fx "handoff log: ${home}/.local/state/no-homework/handoffs.tsv" <<< "$output"
}

@test "hw doctor warns about another hw first on PATH" {
  local fake="$XDG_STATE_HOME/fakebin"
  mkdir -p "$fake"
  printf '#!/bin/sh\nexit 0\n' > "$fake/hw"
  chmod +x "$fake/hw"
  PATH="$fake:$PATH" run "$HW" doctor
  [ "$status" -eq 0 ]
  grep -F "warning: another hw is first on PATH: $fake/hw" <<< "$output"
  grep -F "this hw: $HW" <<< "$output"
}

@test "hw doctor prints no PATH warning when this hw is first" {
  local dir
  dir="$(dirname "$HW")"
  PATH="$dir:$PATH" run "$HW" doctor
  [ "$status" -eq 0 ]
  ! grep -q 'another hw' <<< "$output"
}

@test "unknown subcommand exits 2" {
  run --separate-stderr "$HW" bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
}

@test "hw with no args and doctor --bogus exit 2 and write nothing" {
  run --separate-stderr "$HW"
  [ "$status" -eq 2 ]
  run --separate-stderr "$HW" doctor --bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
  [ ! -e "$XDG_STATE_HOME/no-homework" ]
}

@test "HW_NOW overrides the clock in hw doctor" {
  export HW_NOW="1234567890"
  run "$HW" doctor
  [ "$status" -eq 0 ]
  grep -Fx "now: 1234567890" <<< "$output"
}

@test "state dir is a temp dir" {
  local dir="$XDG_STATE_HOME"
  [ -d "$dir" ]
  [[ "$dir" == "${TMPDIR:-/tmp}/"* ]] || false
  [ "$HW_NOW" = "1000000000" ]
  teardown_state_dir
  [ ! -e "$dir" ]
}

@test "hw doctor reports hooks for each host" {
  local h
  for h in claude codex copilot; do
    run "$HW" doctor --host "$h"
    [ "$status" -eq 0 ]
    grep -Fx "hooks ($h): present, runs stop.sh" <<< "$output"
  done
  local fake="$XDG_STATE_HOME/plugin"
  mkdir -p "$fake"
  cp -R "$(dirname "$HW")/../bin" "$fake/bin"
  mkdir -p "$fake/hooks"
  run "$fake/bin/hw" doctor --host codex
  [ "$status" -eq 0 ]
  grep -Fx "hooks (codex): missing" <<< "$output"
  printf '{"hooks":{}}\n' > "$fake/hooks/codex.json"
  run "$fake/bin/hw" doctor --host codex
  grep -Fx "hooks (codex): missing, does not name stop.sh" <<< "$output"
}

@test "hw doctor rejects an unknown host" {
  run --separate-stderr "$HW" doctor --host bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
}

# Run hw doctor --host $2 with HOME set to $1 and the host's config-dir
# overrides unset.
doctor_host() {
  HOME="$1" run env -u CLAUDE_CONFIG_DIR -u CODEX_HOME -u COPILOT_HOME "$HW" doctor --host "$2"
}

@test "hw doctor --host says plainly when the host config is not found" {
  local home="$XDG_STATE_HOME/emptyhome" h
  mkdir -p "$home"
  for h in claude codex copilot; do
    doctor_host "$home" "$h"
    [ "$status" -eq 0 ]
    grep -Fx "config ($h): not found, cannot verify" <<< "$output"
  done
}

@test "hw doctor --host reads the host's own installed config" {
  local home="$XDG_STATE_HOME/home" settings
  settings="$home/.claude/settings.json"
  mkdir -p "$home/.claude" "$home/.codex/plugins/cache/mk/no-homework/0.1.0" "$home/.copilot/installed-plugins/mk/no-homework"
  printf '{"enabledPlugins":{"no-homework@skills-with-teeth":true}}\n' > "$settings"
  doctor_host "$home" claude
  [ "$status" -eq 0 ]
  grep -Fx "config (claude): plugin enabled in $settings" <<< "$output"
  printf '{"enabledPlugins":{"no-homework@skills-with-teeth":false}}\n' > "$settings"
  doctor_host "$home" claude
  grep -Fx "config (claude): plugin not enabled in $settings" <<< "$output"
  doctor_host "$home" codex
  grep -Fx "config (codex): plugin installed at $home/.codex/plugins/cache/mk/no-homework/0.1.0" <<< "$output"
  grep -F "trust" <<< "$output"
  doctor_host "$home" copilot
  grep -Fx "config (copilot): plugin installed at $home/.copilot/installed-plugins/mk/no-homework" <<< "$output"
  rm -rf "$home/.codex/plugins/cache/mk"
  doctor_host "$home" codex
  [ "$status" -eq 0 ]
  grep -Fx "config (codex): plugin not installed under $home/.codex/plugins" <<< "$output"
}
