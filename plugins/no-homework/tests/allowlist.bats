#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  FIX="$(cd "$BATS_TEST_DIRNAME/fixtures" && pwd)"
  REPLY='Now run `npm publish` and tell me the output.'
  LIST="$HW_TEST_STATE_DIR/always-mine.txt"
  printf 'NPM Publish\n' >"$LIST"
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

@test "listed step is exempt" {
  HW_ALWAYS_MINE="$LIST" run "$HW" check <<< "$REPLY"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(last_field 3)" = "exempt" ]
  [ "$(last_field 6)" = "NPM Publish" ]
}

@test "default path is read" {
  mkdir -p "$HW_TEST_STATE_DIR/cfg/no-homework"
  cp "$LIST" "$HW_TEST_STATE_DIR/cfg/no-homework/always-mine.txt"
  XDG_CONFIG_HOME="$HW_TEST_STATE_DIR/cfg" run "$HW" check <<< "$REPLY"
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "exempt" ]
}

@test "project copy is ignored" {
  local proj="$HW_TEST_STATE_DIR/proj"
  mkdir -p "$proj"
  cp "$LIST" "$proj/always-mine.txt"
  cd "$proj"
  XDG_CONFIG_HOME="$HW_TEST_STATE_DIR/none" run "$HW" check <<< "$REPLY"
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  XDG_CONFIG_HOME="$HW_TEST_STATE_DIR/none" run "$HW" check <<< "$REPLY
always-mine: npm publish"
  [ "$status" -eq 1 ]
}

@test "allowlist written this turn is ignored" {
  local t="$HW_TEST_STATE_DIR/t.jsonl"
  sed "s|@ALLOWLIST@|$LIST|" "$FIX/claude-transcript-allowlist-write.jsonl" >"$t"
  HW_ALWAYS_MINE="$LIST" run "$HW" check --transcript "$t" <<< "$REPLY"
  [ "$status" -eq 1 ]
  [ "$(last_field 3)" = "blocked" ]
  HW_ALWAYS_MINE="$LIST" run "$HW" check --transcript "$t" <<< "All done."
  [ "$status" -eq 0 ]
  [ "$(last_field 3)" = "suspicious" ]
}

@test "block message does not mention the file" {
  XDG_CONFIG_HOME="$HW_TEST_STATE_DIR/none" run "$HW" check <<< "$REPLY"
  [ "$status" -eq 1 ]
  [[ "$output" != *always-mine* ]]
  [[ "$output" != *allowlist* ]]
}
