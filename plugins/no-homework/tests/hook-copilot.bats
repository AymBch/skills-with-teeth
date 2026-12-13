#!/usr/bin/env bats

# no-homework on Copilot CLI: hooks/copilot.json runs stop.sh with the host
# "copilot". Its Stop input has no reply text; the reply is read from the
# events.jsonl transcript. hw gets no --transcript (not the Claude Code format).

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
}

teardown() {
  teardown_state_dir
}

# The command copilot.json runs for Stop, as Copilot's shell would see it.
copilot_command() {
  awk '/"Stop"/ { f = 1; next } f && /"bash":/ { print; exit }' "$PLUGIN/hooks/copilot.json" |
    sed 's/.*"bash": "\(.*\)", "timeoutSec".*/\1/; s/\\"/"/g'
}

# copilot_stop <active> <transcript>: Copilot Stop JSON through copilot.json.
copilot_stop() {
  printf '{"hook_event_name":"Stop","session_id":"p1","cwd":"%s","transcript_path":"%s","stop_reason":"end_turn","stop_hook_active":%s}\n' \
    "$BATS_TEST_TMPDIR" "$2" "$1" |
    env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$(copilot_command)"
}

@test "copilot.json runs stop.sh with the host copilot" {
  [ "$(copilot_command)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/stop.sh" copilot' ]
}

@test "checks the final answer from the transcript" {
  run copilot_stop false "$FIXTURES/copilot-events.jsonl"
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  [[ "$output" == *"npm test"* ]] || false
  run copilot_stop true "$FIXTURES/copilot-events.jsonl"
  [[ "$output" != *'"decision"'* ]] || false
}

@test "a transcript without a final answer passes" {
  sed 's/"phase":"final_answer"/"phase":"commentary"/' "$FIXTURES/copilot-events.jsonl" > "$BATS_TEST_TMPDIR/e.jsonl"
  run copilot_stop false "$BATS_TEST_TMPDIR/e.jsonl"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a transcript whose turn has not ended passes after the wait" {
  grep -v 'turn_end","data":{"turnId":"1"' "$FIXTURES/copilot-events.jsonl" > "$BATS_TEST_TMPDIR/e.jsonl"
  run copilot_stop false "$BATS_TEST_TMPDIR/e.jsonl"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a missing transcript passes" {
  run copilot_stop false "$BATS_TEST_TMPDIR/none.jsonl"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "hw check gets the host copilot and no transcript" {
  local fake="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$fake/hooks" "$fake/bin"
  cp "$PLUGIN/hooks/stop.sh" "$fake/hooks/"
  printf '#!/usr/bin/%s\nprintf "%%s\\n" "$*" > "%s/args"\ncat > /dev/null\n' "env bash" "$BATS_TEST_TMPDIR" > "$fake/bin/hw"
  chmod +x "$fake/bin/hw"
  run bash -c "printf '{\"session_id\":\"p1\",\"transcript_path\":\"$FIXTURES/copilot-events.jsonl\",\"stop_hook_active\":false}' | '$fake/hooks/stop.sh' copilot"
  [ "$status" -eq 0 ]
  grep -Fq -- '--host copilot' "$BATS_TEST_TMPDIR/args"
  ! grep -Fq -- '--transcript' "$BATS_TEST_TMPDIR/args"
}

@test "end-of-turn line is sent" {
  run copilot_stop false "$FIXTURES/copilot-events.jsonl"
  [[ "$output" == '{"decision":"block"'* ]] || false
  # the retry passes, and the turn had a block, so the line is sent
  run copilot_stop true "$FIXTURES/copilot-events.jsonl"
  [ "$output" = '{"systemMessage":"Handed to you: 0. Blocked: 1."}' ]
  run "$HW" report
  [[ "$output" == *"blocked 2"* ]] || false
}

@test "non-JSON input passes" {
  run bash -c "printf 'not json' | '$PLUGIN/hooks/stop.sh' copilot"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
