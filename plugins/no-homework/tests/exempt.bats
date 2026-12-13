#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  FIX="$(cd "$BATS_TEST_DIRNAME/fixtures" && pwd)"
  REPLY='Now run `make deploy` and tell me the output.'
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

@test "how do I exempts the reply" {
  run "$HW" check --transcript "$FIX/claude-transcript-howto.jsonl" <<< "$REPLY"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(last_field 3)" = "exempt" ]
  [ "$(last_field 6)" = "how do I" ]
}

@test "exemption covers only that reply" {
  run "$HW" check --transcript "$FIX/claude-transcript-neutral.jsonl" <<< "$REPLY"
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
}

@test "every trigger exempts" {
  local t n=0 f
  for t in "how do I" "how can I" "what's the command" "steps to" "walk me through" \
    "show me how" "give me the command" "I'll run it" "let me run" "don't run"; do
    n=$((n + 1))
    f="$HW_TEST_STATE_DIR/t$n.jsonl"
    printf '{"type":"user","message":{"role":"user","content":"Please, %s this thing"}}\n' \
      "$(printf '%s' "$t" | tr '[:lower:]' '[:upper:]')" >"$f"
    run "$HW" check --transcript "$f" <<< "$REPLY"
    [ "$status" -eq 0 ]
    [ "$(last_field 3)" = "exempt" ]
    [ "$(last_field 6)" = "$t" ]
  done
}

@test "tool result is not the prompt" {
  run "$HW" check --transcript "$FIX/claude-transcript-toolresult.jsonl" <<< "$REPLY"
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
}

@test "no transcript, no exemption" {
  run "$HW" check <<< "$REPLY"
  [ "$status" -eq 1 ]
  printf 'not json at all\n\x01\x02\n' >"$HW_TEST_STATE_DIR/junk.jsonl"
  run "$HW" check --transcript "$HW_TEST_STATE_DIR/junk.jsonl" <<< "$REPLY"
  [ "$status" -eq 1 ]
  run "$HW" check --transcript "$HW_TEST_STATE_DIR/missing.jsonl" <<< "$REPLY"
  [ "$status" -eq 1 ]
  : >"$HW_TEST_STATE_DIR/empty.jsonl"
  run "$HW" check --transcript "$HW_TEST_STATE_DIR/empty.jsonl" <<< "$REPLY"
  [ "$status" -eq 1 ]
  run "$HW" check --transcript "$HW_TEST_STATE_DIR" <<< "$REPLY"
  [ "$status" -eq 1 ]
}
