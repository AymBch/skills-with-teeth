#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"
FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/claude" && pwd)"

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  unset EST_MODE CLAUDE_CODE_ENTRYPOINT
  SESSION="$(sed -n 's/.*"session_id":"\([^"]*\)".*/\1/p' "$FIXTURES/Stop.json")"
  printf 'Login screen\tAgent\tS\nSignup screen\tAgent\tS\n' | "$EST" plan >/dev/null
}

teardown() {
  teardown_state_dir
}

# stop_json <reply>: the Claude Stop fixture with its reply text replaced.
stop_json() {
  sed 's/"last_assistant_message":"[^"]*"/"last_assistant_message":"'"$1"'"/; s#"cwd":"[^"]*"#"cwd":"'"$BATS_TEST_TMPDIR"'"#' "$FIXTURES/Stop.json"
}

# host_stop_json <host> <reply>: the recorded Codex or Copilot Stop payload
# with this reply (Copilot reads it from a transcript built from its recorded
# tail) and cwd set to the test dir.
host_stop_json() {
  local dir
  dir="$(cd "$FIXTURES/../$1" && pwd)"
  if [ "$1" = copilot ]; then
    sed 's/"content":"Hi\."/"content":"'"$2"'"/' "$dir/transcript-tail.jsonl" > "$BATS_TEST_TMPDIR/events.jsonl"
    sed 's#"transcript_path":"[^"]*"#"transcript_path":"'"$BATS_TEST_TMPDIR/events.jsonl"'"#; s#"cwd":"[^"]*"#"cwd":"'"$BATS_TEST_TMPDIR"'"#' "$dir/Stop.json"
  else
    sed 's/"last_assistant_message":"[^"]*"/"last_assistant_message":"'"$2"'"/; s#"cwd":"[^"]*"#"cwd":"'"$BATS_TEST_TMPDIR"'"#' "$dir/Stop.json"
  fi
}

# A finished task (a pending report line) and a new active one (so ticks land).
pending_report() {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  EST_NOW=0 "$EST" tick work --session "$SESSION"
  EST_NOW=1500 "$EST" done "Login screen" >/dev/null
  EST_NOW=1500 "$EST" start "Signup screen" >/dev/null
}

BROKEN='Sure! This will take 2-3 weeks. Want me to start?'

@test "entrypoint and override decide the mode" {
  local v
  for v in sdk-cli sdk-ts sdk-py claude-code-github-action; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$EST" mode
    [ "$status" -eq 0 ]
    [ "$output" = headless ]
  done
  for v in cli claude-vscode some-future-value ""; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$EST" mode
    [ "$status" -eq 0 ]
    [ "$output" = interactive ]
  done
  run "$EST" mode
  [ "$output" = interactive ]
  EST_MODE=interactive CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$EST" mode
  [ "$output" = interactive ]
  EST_MODE=headless CLAUDE_CODE_ENTRYPOINT=cli run "$EST" mode
  [ "$output" = headless ]
  EST_MODE=headless run "$EST" mode
  [ "$output" = headless ]
  EST_MODE=banana CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$EST" mode
  [ "$status" -eq 0 ]
  [ "$output" = interactive ]
}

@test "headless Stop never blocks" {
  CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/stop.sh" < <(stop_json "$BROKEN")
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "headless Stop is silent and still ticks" {
  pending_report
  CLAUDE_CODE_ENTRYPOINT=sdk-cli EST_NOW=1600 run "$HOOKS/stop.sh" < <(stop_json "Done.")
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q "^1600	$SESSION	idle	demo$" "$EST_TEST_STATE_DIR"/*/ticks.tsv
}

@test "interactive Stop is unchanged" {
  CLAUDE_CODE_ENTRYPOINT=cli run "$HOOKS/stop.sh" < <(stop_json "$BROKEN")
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false

  pending_report
  CLAUDE_CODE_ENTRYPOINT=cli EST_NOW=1600 run "$HOOKS/stop.sh" < <(stop_json "Done.")
  [ "$status" -eq 0 ]
  [ "$output" = '{"systemMessage":"honest-estimates: Login screen: estimated 15 min to 45 min, took 25 min, in range"}' ]
}

@test "other hosts ignore the mode" {
  local host
  for host in codex copilot; do
    CLAUDE_CODE_ENTRYPOINT=cli run "$HOOKS/stop.sh" "$host" < <(host_stop_json "$host" "$BROKEN")
    local before="$output"
    CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/stop.sh" "$host" < <(host_stop_json "$host" "$BROKEN")
    [ "$status" -eq 0 ]
    [[ "$output" == '{"decision":"block","reason":"'* ]] || false
    [ "$output" = "$before" ]
  done
}
