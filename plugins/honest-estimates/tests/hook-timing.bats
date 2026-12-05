#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"
  printf 'Login screen\tAgent\tS\n' | "$EST" plan >/dev/null
}

teardown() {
  teardown_state_dir
}

# hook <epoch> <script> <event name>: feed Claude Code hook JSON to an adapter.
hook() {
  printf '{"session_id":"s1","cwd":"%s","hook_event_name":"%s","stop_hook_active":false}\n' \
    "$BATS_TEST_TMPDIR" "$3" | EST_NOW="$1" "$HOOKS/$2"
}

@test "hooks.json wires the prompt, Stop and session-end adapters" {
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle"
  python3 -m json.tool "$HOOKS/hooks.json" >/dev/null
  grep -q 'user-prompt-submit.sh' "$HOOKS/hooks.json"
  grep -q 'stop.sh' "$HOOKS/hooks.json"
  grep -q 'session-end.sh' "$HOOKS/hooks.json"
}

@test "adapters tick work and idle; the time between turns is not counted" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null

  run hook 100 user-prompt-submit.sh UserPromptSubmit
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run hook 700 stop.sh Stop
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run hook 5000 user-prompt-submit.sh UserPromptSubmit
  run hook 5600 session-end.sh SessionEnd
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  run env EST_NOW=9000 "$EST" done "Login screen"
  [[ "$output" == *"took 20 min"* ]] || false
}

@test "an adapter exits 0 and prints nothing on JSON with no session" {
  run bash -c "printf '{}' | '$HOOKS/user-prompt-submit.sh'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
