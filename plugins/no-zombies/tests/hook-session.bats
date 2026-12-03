#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  LDIR="$XDG_STATE_HOME/no-zombies"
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

alive() {
  kill -0 "$1" 2>/dev/null
}

# Start a tracked process in its own process group, outside nz.
start_group_proc() {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

# Record <pid> as an Owned process of <session>.
ledger_entry() {
  NZ_SESSION="$1" nz_ledger_append process "$2" "$(nz_proc_start_time "$2")" "$2" "sleep 600" "$(date +%s)" Owned
}

wait_gone() {
  local i=0
  while alive "$1" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$1"
}

event() {
  printf '{"session_id":"%s","transcript_path":"/x/t.jsonl","cwd":"/x","hook_event_name":"%s"}' "$1" "$2"
}

@test "SessionEnd runs nz clean for the session in the JSON; a Decoy and other sessions survive" {
  local mine other decoy
  mine="$(start_group_proc)"
  other="$(start_group_proc)"
  decoy="$(start_group_proc)"
  ledger_entry end-session "$mine"
  ledger_entry other-session "$other"
  run "$HOOKS/session-end.sh" <<< "$(event end-session SessionEnd)"
  [ "$status" -eq 0 ]
  wait_gone "$mine"
  alive "$other"
  alive "$decoy"
  [ ! -s "$LDIR/end-session.tsv" ]
}

@test "SessionStart runs nz sweep: a crashed session is cleaned, a Decoy and a live session survive" {
  local crashed live decoy owner
  crashed="$(start_group_proc)"
  live="$(start_group_proc)"
  decoy="$(start_group_proc)"
  owner="$(start_group_proc)"
  ledger_entry crashed-session "$crashed"
  local gone
  gone="$(start_group_proc)"
  NZ_SESSION=crashed-session NZ_SESSION_PID="$gone" nz_session_record
  kill "$gone"
  wait_gone "$gone"
  ledger_entry live-session "$live"
  NZ_SESSION=live-session NZ_SESSION_PID="$owner" "$NZ" sweep
  NZ_SESSION_PID="$owner" run "$HOOKS/session-start.sh" <<< "$(event new-session SessionStart)"
  [ "$status" -eq 0 ]
  wait_gone "$crashed"
  alive "$live"
  alive "$decoy"
  [ ! -e "$LDIR/crashed-session.tsv" ]
  [ -s "$LDIR/live-session.tsv" ]
  [ -f "$LDIR/new-session.session" ]
}

@test "SessionStart records the hook's parent as the session owner by default" {
  run "$HOOKS/session-start.sh" <<< "$(event owner-session SessionStart)"
  [ "$status" -eq 0 ]
  [ -f "$LDIR/owner-session.session" ]
}

@test "session hooks exit 0 and do nothing on broken or incomplete input" {
  local victim bad hook
  victim="$(start_group_proc)"
  ledger_entry some-session "$victim"
  for hook in session-end.sh session-start.sh; do
    for bad in '' 'not json' '{"hook_event_name":"SessionEnd"}' '{"session_id":"../x"}' '{"session_id":""}' '{"session_id":"a b"}'; do
      run "$HOOKS/$hook" <<< "$bad"
      [ "$status" -eq 0 ]
      [ -z "$output" ]
    done
  done
  alive "$victim"
  [ -s "$LDIR/some-session.tsv" ]
}

@test "session hooks exit 0 even when nz refuses (Ledger dir writable by others)" {
  mkdir -p "$LDIR"
  chmod 0777 "$LDIR"
  run "$HOOKS/session-end.sh" <<< "$(event s1 SessionEnd)"
  [ "$status" -eq 0 ]
  run "$HOOKS/session-start.sh" <<< "$(event s1 SessionStart)"
  [ "$status" -eq 0 ]
  chmod 0700 "$LDIR"
}
