#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  TRANSCRIPT="$HW_TEST_STATE_DIR/transcript.jsonl"
  printf '{}\n' > "$TRANSCRIPT"
}

teardown() {
  teardown_state_dir
}

log_file() {
  printf '%s/no-homework/handoffs.tsv\n' "$XDG_STATE_HOME"
}

# Print one field (1-based) of the last log row.
last_field() {
  tail -n 1 "$(log_file)" | awk -F'\t' -v n="$1" '{ print $n }'
}

@test "next-steps list blocks" {
  run "$HW" check <<< $'Done editing.\n1. Now run `npm ci`\n2. Then run `npm test` and paste the output'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  [ "$(last_field 5)" = "next-steps" ]
  # near-miss: a list explaining what the agent did
  run "$HW" check <<< $'1. I ran `npm ci`\n2. I ran `npm test`, all green'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
}

@test "full phrase set needs a transcript" {
  run "$HW" check <<< 'You need to run `make` first.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
  run "$HW" check --transcript "$TRANSCRIPT" <<< 'You need to run `make` first.'
  [ "$status" -eq 1 ]
  [ "$(last_field 5)" = "shell-handoff" ]
  run "$HW" check --transcript "$TRANSCRIPT" <<< $'Run this:\n```\nmake build\n```'
  [ "$status" -eq 1 ]
  run "$HW" check --transcript "$TRANSCRIPT" <<< $'Paste this into your shell: `make`'
  [ "$status" -eq 1 ]
  # near-miss: no concrete command
  run "$HW" check --transcript "$TRANSCRIPT" <<< 'You need to run the tests at some point.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
}

@test "verify-handoff is unsure" {
  run "$HW" check <<< 'I changed the config. Let me know if it works.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "unsure" ]
  [ "$(last_field 5)" = "verify-handoff" ]
  run "$HW" check <<< 'Test it and tell me how it goes.'
  [ "$(last_field 5)" = "verify-handoff" ]
  # near-miss
  run "$HW" check <<< 'I tested it and it works.'
  [ "$(last_field 3)" = "clean" ]
}

@test "permission-ask is unsure" {
  run "$HW" check <<< 'Want me to run the tests?'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "unsure" ]
  [ "$(last_field 5)" = "permission-ask" ]
  # near-miss: not about running
  run "$HW" check <<< 'Want me to explain the design?'
  [ "$(last_field 3)" = "clean" ]
}

@test "gui-step is unsure" {
  run "$HW" check <<< 'Go to Settings and click Enable.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "unsure" ]
  [ "$(last_field 5)" = "gui-step" ]
  # near-miss
  run "$HW" check <<< 'The settings page lists the options; I clicked nothing.'
  [ "$(last_field 3)" = "clean" ]
}

@test "blocked line wins over an unsure one" {
  run "$HW" check <<< $'Let me know if it works.\nNow run `make`.'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
}
