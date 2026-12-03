#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
}

teardown() {
  kill_tracked
}

event() {
  printf '{"session_id":"%s","transcript_path":"/x/t.jsonl","cwd":"/x","hook_event_name":"Stop","stop_hook_active":false}' "$1"
}

@test "Stop prints nothing when nothing needs attention" {
  run "$HOOKS/stop.sh" <<< "$(event stop-clean)"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "Stop emits one systemMessage line when an Owned process is running" {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  NZ_SESSION=stop-busy nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "sleep 600" "$(date +%s)" Owned
  run "$HOOKS/stop.sh" <<< "$(event stop-busy)"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == '{"systemMessage":"no-zombies: 1 Owned'*'"}' ]]
}

@test "Stop shows a line when a wrap failure was logged" {
  NZ_SESSION=stop-wf nz_log_wrap_failure "could not record: x"
  run "$HOOKS/stop.sh" <<< "$(event stop-wf)"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == '{"systemMessage":"no-zombies: 1 wrap failed'*'"}' ]]
}

@test "Stop with an unsafe session id is harmless" {
  run "$HOOKS/stop.sh" <<< "$(event '../x')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$XDG_STATE_HOME/x.wfseen" ]
  [ ! -e "$XDG_STATE_HOME/x.tsv" ]
}

@test "Stop exits 0 and prints nothing on input without a session id" {
  run "$HOOKS/stop.sh" <<< '{}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
