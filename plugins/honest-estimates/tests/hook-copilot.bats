#!/usr/bin/env bats

# honest-estimates on Copilot CLI: hooks/copilot.json runs the same adapters
# with the host "copilot". Payloads are the ones Copilot CLI 1.0.121 sent to
# the hook probe (tests/hosts/fixtures/copilot, docs/hosts/copilot.md). Its
# Stop input has no reply text; the reply is read from the transcript.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/copilot" && pwd)"
  WORK="$(mktemp -d)"
  printf 'Login screen\tAgent\tS\n' | "$EST" plan >/dev/null
}

teardown() {
  rm -rf "$WORK"
  teardown_state_dir
}

# The command copilot.json runs for an event, as Copilot's shell would see it.
copilot_command() {
  awk -v ev="\"$1\"" 'index($0, ev) { f = 1; next } f && /"bash":/ { print; exit }' "$PLUGIN/hooks/copilot.json" |
    sed 's/.*"bash": "\(.*\)", "timeoutSec".*/\1/; s/\\"/"/g'
}

# copilot_hook <epoch> <event> [json]: run copilot.json's command for an event
# on a recorded payload (or the given JSON), from the plugin root as Copilot
# does, with the plugin root it sets.
copilot_hook() {
  local json="${3:-$(cat "$FIXTURES/$2.json")}"
  (cd "$PLUGIN" && printf '%s\n' "$json" | env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" EST_NOW="$1" bash -c "$(copilot_command "$2")")
}

# transcript <reply> [phase]: a transcript whose last assistant.message holds
# the reply, built from the recorded tail.
transcript() {
  sed -e "s/\"content\":\"Hi\\.\"/\"content\":\"$1\"/" -e "s/\"phase\":\"final_answer\"/\"phase\":\"${2:-final_answer}\"/" \
    "$FIXTURES/transcript-tail.jsonl" > "$WORK/events.jsonl"
}

# The recorded Stop payload pointing at $WORK/events.jsonl, with the given
# stop_hook_active value.
stop_json() {
  sed -e "s/\"stop_hook_active\":false/\"stop_hook_active\":$1/" \
      -e "s|\"transcript_path\":\"[^\"]*\"|\"transcript_path\":\"$WORK/events.jsonl\"|" "$FIXTURES/Stop.json"
}

@test "copilot.json runs the three adapters through bash with the host copilot" {
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle"
  python3 -m json.tool "$PLUGIN/hooks/copilot.json" >/dev/null
  [ "$(copilot_command UserPromptSubmit)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/user-prompt-submit.sh" copilot' ]
  [ "$(copilot_command Stop)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/stop.sh" copilot' ]
  [ "$(copilot_command SessionEnd)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/session-end.sh" copilot' ]
}

@test "recorded Copilot payloads measure Agent time between prompt and Stop" {
  transcript "Done."
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  run copilot_hook 100 UserPromptSubmit
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run copilot_hook 700 Stop "$(stop_json false)"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run copilot_hook 5000 SessionEnd
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run env EST_NOW=9000 "$EST" done "Login screen"
  [[ "$output" == *"took 10 min"* ]] || false
}

@test "a Copilot reply with a bare estimate in weeks, read from the transcript, is blocked once" {
  transcript "This will take 2-3 weeks."
  run copilot_hook 700 Stop "$(stop_json false)"
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  run copilot_hook 710 Stop "$(stop_json true)"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "a Copilot reply written just after the Stop hook starts is still checked" {
  transcript "This will take 2-3 weeks."
  mv "$WORK/events.jsonl" "$WORK/later.jsonl"
  : > "$WORK/events.jsonl"
  (sleep 0.5; cat "$WORK/later.jsonl" >> "$WORK/events.jsonl") &
  run copilot_hook 700 Stop "$(stop_json false)"
  wait
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
}

@test "the previous turn's Copilot reply is not checked again" {
  transcript "This will take 2-3 weeks."
  printf '%s\n' '{"type":"user.message","data":{"content":"next"}}' >> "$WORK/events.jsonl"
  run copilot_hook 700 Stop "$(stop_json false)"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "a Copilot message that is not the final answer is not checked" {
  transcript "This will take 2-3 weeks." commentary
  run copilot_hook 700 Stop "$(stop_json false)"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "a missing Copilot transcript lets the stop through" {
  run copilot_hook 700 Stop
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
}

@test "Copilot calling a hook twice does no harm" {
  transcript "Done."
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  copilot_hook 100 UserPromptSubmit
  copilot_hook 150 UserPromptSubmit
  copilot_hook 700 Stop "$(stop_json false)"
  copilot_hook 720 Stop "$(stop_json false)"
  copilot_hook 5000 SessionEnd
  copilot_hook 5010 SessionEnd
  run env EST_NOW=9000 "$EST" done "Login screen"
  [[ "$output" == *"took 10 min"* ]] || false
}

@test "each adapter fails open on input that is not JSON, and logs it" {
  local event
  for event in UserPromptSubmit Stop SessionEnd; do
    run copilot_hook 100 "$event" 'not json at all'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
  run "$EST" report --quiet
  [ "$output" = "honest-estimates: failed open 3 times, last: SessionEnd hook (copilot) got input that is not JSON" ]
}

@test "est doctor names Copilot and says where its report is" {
  copilot_hook 100 UserPromptSubmit
  run env EST_NOW=400 "$EST" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"hooks: copilot, last ran 5 min ago"* ]] || false
  [[ "$output" == *"copilot: the end-of-turn report is not shown there; run est report to see it"* ]] || false
  [[ "$output" != *"codex:"* ]] || false
}
