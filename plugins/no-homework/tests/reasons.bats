#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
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

@test "needs-approval needs a risky word" {
  run "$HW" check <<< '[you · needs-approval] Please deploy this to production.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  [ "$(last_field 4)" = "needs-approval" ]
  run "$HW" check <<< '[you · needs-approval] Look at the colours.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "suspicious" ]
}

@test "needs-credentials needs a credential word" {
  run "$HW" check <<< '[you · needs-credentials] Paste the API key into .env.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  run "$HW" check <<< '[you · needs-credentials] Open the settings page.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "suspicious" ]
}

@test "no-access with a quoted error passes as tagged" {
  run "$HW" check <<< '[you · no-access] npm install fails here: EACCES'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
}

@test "no-access without a quoted error blocks" {
  run "$HW" check <<< '[you · no-access] Open the admin panel.'
  [ "$status" -eq 1 ]
  grep -Fq 'no reason' <<< "$output"
  grep -Fq 'error' <<< "$output"
  [ "$(last_field 3)" = "blocked" ]
}

@test "your-choice with a fenced command is suspicious" {
  run "$HW" check <<< $'[you · your-choice] Pick one:\n```\nnpm test\n```'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "suspicious" ]
  run "$HW" check <<< '[you · your-choice] Pick the name for the new project.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
}

@test "worst status wins" {
  run "$HW" check <<< $'[you · needs-approval] Deploy it.\n[you · needs-credentials] Open the page.'
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$(log_file)" | tr -d ' ')" -eq 1 ]
  [ "$(last_field 3)" = "suspicious" ]
  run "$HW" check <<< $'[you · needs-credentials] Open the page.\n[you · no-access] Open the panel.'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
}
