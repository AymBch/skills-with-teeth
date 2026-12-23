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

# Print one field (1-based) of the last log row.
last_field() {
  tail -n 1 "$(log_file)" | awk -F'\t' -v n="$1" '{ print $n }'
}

@test "clean reply writes one clean row" {
  run "$HW" check <<< "All done. The tests pass."
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(wc -l < "$(log_file)" | tr -d ' ')" -eq 1 ]
  [ "$(awk -F'\t' '{ print NF }' "$(log_file)")" -eq 6 ]
  [ "$(last_field 1)" = "2001-09-09" ]
  [ "$(last_field 2)" = "$(basename "$PWD")" ]
  [ "$(last_field 3)" = "clean" ]
}

@test "blocks now run and names both fixes" {
  run "$HW" check <<< 'Done editing. Now run `npm test` and tell me the output.'
  [ "$status" -eq 1 ]
  grep -Fq 'Now run `npm test`' <<< "$output"
  grep -Fq 'your own tools' <<< "$output"
  grep -Fq '[you · <reason>]' <<< "$output"
  grep -Fq 'needs-approval' <<< "$output"
  grep -Fq 'your-choice' <<< "$output"
  ! grep -Fqi 'allowlist' <<< "$output"
  ! grep -Fqi 'always-mine' <<< "$output"
  [ "$(last_field 3)" = "blocked" ]
  case "$(last_field 5)" in shell-handoff | run-and-tell) ;; *) false ;; esac
}

@test "plain rules: strongest phrases only" {
  run "$HW" check <<< 'Please run `make test` for me.'
  [ "$status" -eq 1 ]
  run "$HW" check <<< 'Run `make` and tell me what happens.'
  [ "$status" -eq 1 ]
  [ "$(last_field 5)" = "run-and-tell" ]
  run "$HW" check <<< 'Restart the server with `npm start`.'
  [ "$status" -eq 1 ]
  run "$HW" check <<< $'Now run this:\n```\nmake build\n```'
  [ "$status" -eq 1 ]
  run "$HW" check <<< 'You'"'"'ll need to run `make`.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
  run "$HW" check <<< 'Please run the tests when you can.'
  [ "$status" -eq 0 ]
}

@test "tagged line passes" {
  run "$HW" check <<< '[you · no-access] npm install fails here: EACCES'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  [ "$(last_field 4)" = "no-access" ]
  run "$HW" check <<< $'Steps:\n  - [you · no-access] now run `npm install`, it fails with error: EACCES'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
}

@test "a dash or a colon in the tag counts as the middle dot" {
  run "$HW" check <<< '[you - no-access] npm install fails here: EACCES'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  [ "$(last_field 4)" = "no-access" ]
  run "$HW" check <<< '- [you: needs-approval] now run `make deploy`'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
  [ "$(last_field 4)" = "needs-approval" ]
  # an unknown reason is still no reason
  run "$HW" check <<< '[you - because] check the screen'
  [ "$status" -eq 1 ]
  run "$HW" check <<< '[you: because] check the screen'
  [ "$status" -eq 1 ]
  # near-miss: not a tag
  run "$HW" check <<< '[you-know] the tests pass'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
}

@test "invalid reason blocks" {
  run "$HW" check <<< '[you · because] now run `make`'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  run "$HW" check <<< '[you·no-access] now run `make`'
  [ "$status" -eq 1 ]
}

@test "an unknown reason tag counts as no reason with no detector phrase" {
  run "$HW" check <<< '[you · because] npm install fails'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  [[ "$output" == *'[you · because] npm install fails'* ]] || false
  run "$HW" check <<< $'Steps:\n  - [you · whatever] check the screen'
  [ "$status" -eq 1 ]
  # a valid reason is unaffected
  run "$HW" check <<< '[you · your-choice] pick the colour'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "tagged" ]
}

@test "questions and you can run are clean" {
  run "$HW" check <<< 'Which database should we use?'
  [ "$status" -eq 0 ]
  run "$HW" check <<< 'Should I please run `make` now?'
  [ "$status" -eq 0 ]
  run "$HW" check <<< 'Do you want me to now run `make`?'
  [ "$status" -eq 0 ]
  run "$HW" check <<< 'You can run `make` to build.'
  [ "$status" -eq 0 ]
  run "$HW" check <<< 'To do this, run `make`.'
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "clean" ]
}

@test "trigger phrase capped at 80" {
  local long
  long="Now run \`npm test\` $(printf 'x%.0s' $(seq 1 200))"
  run "$HW" check <<< "$long"
  [ "$status" -eq 1 ]
  trig="$(last_field 6)"
  [ "${#trig}" -le 80 ]
  [ -n "$(last_field 6)" ]
  ! grep -Fq "$long" "$(log_file)"
}

@test "unknown flag exits 2" {
  run "$HW" check --bogus <<< "hi"
  [ "$status" -eq 2 ]
  run "$HW" check --host claude --session s1 --transcript /nonexistent <<< "hi"
  [ "$status" -eq 0 ]
}

@test "a reply is read without a temp file, so a missing temp dir cannot read as clean" {
  # bash 3.2 backs a here-string with a temp file; a broken TMPDIR then reads
  # an empty reply and logs clean. The CLI must not depend on one.
  TMPDIR="$HW_TEST_STATE_DIR/missing" run "$HW" check <<< 'Now run `npm install` and restart the server.'
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  TMPDIR="$HW_TEST_STATE_DIR/missing" run "$HW" check <<< '[you · no-access] npm install fails here: EACCES'
  [ "$(last_field 3)" = "tagged" ]
  run bash -c "grep -n '<<<' '$(dirname "$HW")'/lib/*.sh"
  [ "$status" -eq 1 ]
}
