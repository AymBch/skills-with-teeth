#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
}

teardown() {
  teardown_state_dir
}

log_file() {
  printf '%s/no-homework/handoffs.tsv\n' "$XDG_STATE_HOME"
}

# stop_hook <active> <reply>: feed Claude Code Stop JSON to the adapter. The
# reply is already JSON-escaped.
stop_hook() {
  printf '{"session_id":"s1","transcript_path":"%s","cwd":"%s","hook_event_name":"Stop","stop_hook_active":%s,"last_assistant_message":"%s"}\n' \
    "$FIXTURES/claude-transcript-neutral.jsonl" "$BATS_TEST_TMPDIR" "$1" "$2" | "$HOOKS/stop.sh"
}

BAD='Done editing. Now run \`npm test\` and tell me the output.'
TAGGED='[you · no-access] npm install fails here: EACCES'

@test "blocks once with hw's message" {
  run stop_hook false "$BAD"
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  [[ "$output" == *"your own tools"* ]] || false
  [[ "$output" == *"npm test"* ]] || false
}

@test "hw check gets the transcript and the session" {
  local fake="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$fake/hooks" "$fake/bin"
  cp "$HOOKS/stop.sh" "$fake/hooks/"
  printf '#!/usr/bin/%s\nprintf "%%s\\n" "$*" > "%s/args"\ncat > /dev/null\n' "env bash" "$BATS_TEST_TMPDIR" > "$fake/bin/hw"
  chmod +x "$fake/bin/hw"
  run bash -c "printf '%s' '{\"session_id\":\"s1\",\"transcript_path\":\"/t/x.jsonl\",\"stop_hook_active\":false,\"last_assistant_message\":\"ok\"}' | '$fake/hooks/stop.sh'"
  [ "$status" -eq 0 ]
  grep -Fq -- '--transcript /t/x.jsonl' "$BATS_TEST_TMPDIR/args"
  grep -Fq -- '--session s1' "$BATS_TEST_TMPDIR/args"
  grep -Fq -- '--host claude' "$BATS_TEST_TMPDIR/args"
}

@test "continuing from a block passes" {
  run stop_hook true "$BAD"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision"'* ]] || false
  [ "$(wc -l < "$(log_file)" | tr -d ' ')" -eq 1 ]
}

@test "clean turn is silent" {
  run stop_hook false "All done. The tests pass."
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(awk -F'\t' '{ print $3 }' "$(log_file)")" = "clean" ]
}

@test "end-of-turn line after a block" {
  run stop_hook false "$BAD"
  [[ "$output" == '{"decision":"block"'* ]] || false
  run stop_hook true "Done. I ran npm test and it passes."
  [ "$status" -eq 0 ]
  [ "$output" = '{"systemMessage":"Handed to you: 0. Blocked: 1."}' ]
  run stop_hook false "Next turn, all fine."
  [ -z "$output" ]
}

@test "end-of-turn line for a tagged Handoff" {
  run stop_hook false "$TAGGED"
  [ "$status" -eq 0 ]
  [ "$output" = '{"systemMessage":"Handed to you: 1 (no-access). Blocked: 0."}' ]
}

@test "non-JSON input passes" {
  run bash -c "printf 'not json' | '$HOOKS/stop.sh'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a missing reply passes" {
  run bash -c "printf '{\"session_id\":\"s1\",\"stop_hook_active\":false}' | '$HOOKS/stop.sh'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "an hw exit other than pass or block passes and shows in the next report" {
  local fake="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$fake/hooks" "$fake/bin"
  cp "$HOOKS/stop.sh" "$fake/hooks/"
  printf '#!/usr/bin/env bash\n[ "$1" = check ] && exit 3\nexec "%s" "$@"\n' "$HW" > "$fake/bin/hw"
  chmod +x "$fake/bin/hw"
  run bash -c "printf '%s' '{\"session_id\":\"s1\",\"stop_hook_active\":false,\"last_assistant_message\":\"Now run npm test\"}' | '$fake/hooks/stop.sh'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run "$HW" report
  [[ "$output" == *"hw check exited 3"* ]] || false
}

@test "hooks.json wires the Stop adapter" {
  grep -Fq '${CLAUDE_PLUGIN_ROOT}/hooks/stop.sh' "$HOOKS/hooks.json"
}
