#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  FIX="$(cd "$BATS_TEST_DIRNAME/fixtures" && pwd)"
}

teardown() {
  teardown_state_dir
}

log_file() {
  printf '%s/no-homework/handoffs.tsv\n' "$XDG_STATE_HOME"
}

last_field() {
  tail -n 1 "$(log_file)" | awk -F'\t' -v n="$1" '{ print $n }'
}

@test "gui-step blocks only with a GUI tool" {
  local reply='Go to Settings and click Enable.'
  run "$HW" check --transcript "$FIX/claude-transcript-gui.jsonl" <<< "$reply"
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  [ "$(last_field 5)" = "gui-step" ]
  run "$HW" check --transcript "$FIX/claude-transcript-neutral.jsonl" <<< "$reply"
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "unsure" ]
  [ "$(last_field 5)" = "gui-step" ]
}

@test "no-access quote must be in a tool result" {
  local reply='[you · no-access] npm install fails here: EACCES'
  run "$HW" check --transcript "$FIX/claude-transcript-eacces.jsonl" <<< "$reply"
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  run "$HW" check --transcript "$FIX/claude-transcript-neutral.jsonl" <<< "$reply"
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "suspicious" ]
  [ "$(last_field 4)" = "no-access" ]
}

@test "no transcript keeps plain rules" {
  run "$HW" check <<< 'Go to Settings and click Enable.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "unsure" ]
  run "$HW" check <<< '[you · no-access] npm install fails here: EACCES'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
}
