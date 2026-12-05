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

@test "the Stop adapter blocks an estimate in weeks once, with a pointer to est plan" {
  run stop_hook 1600 false 'Sure! This will take \"2-3 weeks\".\nWant me to start?'
  [ "$status" -eq 0 ]
  [[ "$output" == '{"decision":"block","reason":"'* ]] || false
  [[ "$output" == *"est plan"* ]] || false

  run stop_hook 1700 true 'Sure! This will take \"2-3 weeks\".\nWant me to start?'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the Stop adapter lets a reply with a correct breakdown through" {
  run stop_hook 1600 false '[est plan] project: demo\nHuman  2 w to 3 w  Foundation  (quote)\nTotal  Human 2 w to 3 w'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a broken est check lets the reply through and is shown in the next report" {
  local fake="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$fake/hooks" "$fake/bin"
  cp "$HOOKS/stop.sh" "$fake/hooks/"
  printf '#!/usr/bin/env bash\n[ "$1" = check ] && exit 3\nexec "%s" "$@"\n' "$EST" > "$fake/bin/est"
  chmod +x "$fake/bin/est"

  run bash -c "printf '%s' '{\"session_id\":\"s1\",\"stop_hook_active\":false,\"last_assistant_message\":\"This will take 2 weeks.\"}' | '$fake/hooks/stop.sh'"
  [ "$status" -eq 0 ]
  [ "$output" = '{"systemMessage":"honest-estimates: failed open: est check exited 3"}' ]
}
