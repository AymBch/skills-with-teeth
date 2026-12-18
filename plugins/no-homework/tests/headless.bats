#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"
FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/claude" && pwd)"

setup() {
  setup_state_dir
  unset HW_MODE CLAUDE_CODE_ENTRYPOINT
}

teardown() {
  teardown_state_dir
}

# stop_json <reply>: the Claude Stop fixture with its reply text replaced.
stop_json() {
  sed 's/"last_assistant_message":"[^"]*"/"last_assistant_message":"'"$1"'"/; s#"cwd":"[^"]*"#"cwd":"'"$BATS_TEST_TMPDIR"'"#' "$FIXTURES/Stop.json"
}

BAD='Done editing. Now run \`npm test\` and tell me the output.'

@test "entrypoint and override decide the mode" {
  local v
  for v in sdk-cli sdk-ts sdk-py claude-code-github-action; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$HW" mode
    [ "$status" -eq 0 ]
    [ "$output" = headless ]
  done
  for v in cli claude-vscode some-future-value ""; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$HW" mode
    [ "$status" -eq 0 ]
    [ "$output" = interactive ]
  done
  run "$HW" mode
  [ "$output" = interactive ]
  HW_MODE=interactive CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HW" mode
  [ "$output" = interactive ]
  HW_MODE=headless CLAUDE_CODE_ENTRYPOINT=cli run "$HW" mode
  [ "$output" = headless ]
  HW_MODE=headless run "$HW" mode
  [ "$output" = headless ]
  HW_MODE=banana CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HW" mode
  [ "$status" -eq 0 ]
  [ "$output" = interactive ]
}

@test "headless Handoff passes silently" {
  CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/stop.sh" < <(stop_json "$BAD")
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "interactive Handoff is blocked" {
  CLAUDE_CODE_ENTRYPOINT=cli run "$HOOKS/stop.sh" < <(stop_json "$BAD")
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
}
