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

# stop_hook <epoch> [stop_hook_active] [reply]: feed Stop hook JSON to the adapter.
stop_hook() {
  printf '{"session_id":"s1","cwd":"%s","hook_event_name":"Stop","stop_hook_active":%s,"last_assistant_message":"%s"}\n' \
    "$BATS_TEST_TMPDIR" "${2:-false}" "${3:-Done.}" | EST_NOW="$1" "$HOOKS/stop.sh"
}

@test "the Stop adapter shows a closed task as a systemMessage" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  EST_NOW=0 "$EST" tick work --session s1
  EST_NOW=1500 "$EST" done "Login screen" >/dev/null
  run stop_hook 1600
  [ "$status" -eq 0 ]
  [ "$output" = '{"systemMessage":"honest-estimates: Login screen: estimated 15 min to 45 min, took 25 min, in range"}' ]
}

@test "the Stop adapter prints nothing when there is nothing to report" {
  run stop_hook 1600
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
