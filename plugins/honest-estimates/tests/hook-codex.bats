#!/usr/bin/env bats

# honest-estimates on Codex: hooks/codex.json runs the same adapters with the
# host "codex". Payloads are the ones Codex CLI 0.174.0 sent to the hook probe
# (tests/hosts/fixtures/codex, docs/hosts/codex.md).

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/codex" && pwd)"
  printf 'Login screen\tAgent\tS\n' | "$EST" plan >/dev/null
}

teardown() {
  teardown_state_dir
}

# The command codex.json runs for an event, as Codex's shell would see it.
codex_command() {
  sed -n "/\"$1\"/,/\"command\":/s/.*\"command\": \"\\(.*\\)\",*$/\\1/p" "$PLUGIN/hooks/codex.json" | head -n 1 | sed 's/\\"/"/g'
}

# codex_hook <epoch> <event> [json]: run codex.json's command for an event on a
# recorded payload (or the given JSON), with the plugin root Codex sets.
codex_hook() {
  local json="${3:-$(cat "$FIXTURES/$2.json")}"
  printf '%s\n' "$json" | env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" EST_NOW="$1" bash -c "$(codex_command "$2")"
}

# The recorded Stop payload with another reply and stop_hook_active value.
stop_json() {
  sed -e "s/\"stop_hook_active\":false/\"stop_hook_active\":$1/" \
      -e "s/\"last_assistant_message\":\"[^\"]*\"/\"last_assistant_message\":\"$2\"/" "$FIXTURES/Stop.json"
}

@test "codex.json runs the three adapters through bash with the host codex" {
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle"
  python3 -m json.tool "$PLUGIN/hooks/codex.json" >/dev/null
  [ "$(codex_command UserPromptSubmit)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/user-prompt-submit.sh" codex' ]
  [ "$(codex_command Stop)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/stop.sh" codex' ]
  [ "$(codex_command SessionEnd)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/session-end.sh" codex' ]
  # Codex stops a SessionEnd hook after at most 3 s.
  grep -A1 'session-end.sh' "$PLUGIN/hooks/codex.json" | grep -q '"timeout": 3'
}

@test "recorded Codex payloads measure Agent time between prompt and Stop" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  run codex_hook 100 UserPromptSubmit
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run codex_hook 700 Stop
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run codex_hook 5000 SessionEnd
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run env EST_NOW=9000 "$EST" done "Login screen"
  [[ "$output" == *"took 10 min"* ]] || false
}

@test "a Codex Stop with a bare estimate in weeks is blocked once" {
  run codex_hook 700 Stop "$(stop_json false 'This will take 2-3 weeks.')"
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  run codex_hook 710 Stop "$(stop_json true 'This will take 2-3 weeks.')"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "a closed task is reported as a systemMessage, which Codex shows" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  codex_hook 100 UserPromptSubmit
  EST_NOW=700 "$EST" done "Login screen" >/dev/null
  run codex_hook 710 Stop
  [ "$status" -eq 0 ]
  [[ "$output" == '{"systemMessage":"'*"Login screen"* ]] || false
}

@test "Codex calling a hook twice does no harm" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  codex_hook 100 UserPromptSubmit
  codex_hook 150 UserPromptSubmit
  codex_hook 700 Stop
  codex_hook 720 Stop
  codex_hook 5000 SessionEnd
  codex_hook 5010 SessionEnd
  run env EST_NOW=9000 "$EST" done "Login screen"
  [[ "$output" == *"took 10 min"* ]] || false
}

@test "each adapter fails open on input that is not hook JSON" {
  local event
  for event in UserPromptSubmit Stop SessionEnd; do
    run codex_hook 100 "$event" 'not json at all'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
}

@test "est doctor names the host whose hooks ran and what Codex needs" {
  run "$EST" doctor
  [[ "$output" == *"hooks: none seen yet"* ]] || false
  [[ "$output" == *"on Codex, trust them first in /hooks"* ]] || false
  codex_hook 100 UserPromptSubmit
  run env EST_NOW=400 "$EST" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"hooks: codex, last ran 5 min ago"* ]] || false
  [[ "$output" == *"each plugin update turns the hooks off until you trust them again in /hooks"* ]] || false
}

@test "the Claude Code adapters, called with no host, are noted as claude" {
  printf '{"session_id":"s1","prompt":"hi"}\n' | EST_NOW=100 "$PLUGIN/hooks/user-prompt-submit.sh"
  run env EST_NOW=130 "$EST" doctor
  [[ "$output" == *"hooks: claude, last ran 30 s ago"* ]] || false
  [[ "$output" != *"codex"* ]] || false
}

@test "est tick refuses an unknown host" {
  run "$EST" tick work --session s1 --host vim
  [ "$status" -ne 0 ]
}
