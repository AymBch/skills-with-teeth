#!/usr/bin/env bats

# no-homework on Codex: hooks/codex.json runs stop.sh with the host "codex".
# Codex gets plain rules: no transcript is passed to hw (the format is not
# verified, docs/spec/no-homework.md).

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

teardown() {
  teardown_state_dir
}

# The command codex.json runs for Stop, as Codex's shell would see it.
codex_command() {
  sed -n '/"Stop"/,/"command":/s/.*"command": "\(.*\)",*$/\1/p' "$PLUGIN/hooks/codex.json" | head -n 1 | sed 's/\\"/"/g'
}

# codex_stop <active> <reply>: Codex Stop JSON through codex.json's command.
codex_stop() {
  printf '{"session_id":"c1","cwd":"%s","hook_event_name":"Stop","stop_hook_active":%s,"last_assistant_message":"%s"}\n' \
    "$BATS_TEST_TMPDIR" "$1" "$2" |
    env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$(codex_command)"
}

BAD='now run \`make\`'

@test "codex.json runs stop.sh with the host codex" {
  [ "$(codex_command)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/stop.sh" codex' ]
}

@test "blocks once, plain rules" {
  run codex_stop false "$BAD"
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  [[ "$output" == *"make"* ]] || false
  run codex_stop true "$BAD"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "hw check gets the host codex and no transcript" {
  local fake="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$fake/hooks" "$fake/bin"
  cp "$PLUGIN/hooks/stop.sh" "$fake/hooks/"
  printf '#!/usr/bin/%s\nprintf "%%s\\n" "$*" > "%s/args"\ncat > /dev/null\n' "env bash" "$BATS_TEST_TMPDIR" > "$fake/bin/hw"
  chmod +x "$fake/bin/hw"
  run bash -c "printf '%s' '{\"session_id\":\"c1\",\"transcript_path\":\"/t/x.jsonl\",\"last_assistant_message\":\"ok\"}' | '$fake/hooks/stop.sh' codex"
  [ "$status" -eq 0 ]
  grep -Fq -- '--host codex' "$BATS_TEST_TMPDIR/args"
  ! grep -Fq -- '--transcript' "$BATS_TEST_TMPDIR/args"
}

@test "non-JSON input passes" {
  run bash -c "printf 'not json' | '$PLUGIN/hooks/stop.sh' codex"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
