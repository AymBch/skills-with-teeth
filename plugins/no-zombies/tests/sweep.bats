#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="sweep-current-$$"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
  LDIR="$XDG_STATE_HOME/no-zombies"
}

teardown() {
  chmod 0700 "$LDIR" 2>/dev/null || true
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

# Start a process in its own process group, outside nz, and track it.
# Prints its PID.
start_group_proc() {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

# Write a Ledger for <session> with one Owned entry for <pid>, recording
# <start> (default: the real start time).
ledger_entry() {
  local session="$1" pid="$2" start="${3:-}"
  [ -n "$start" ] || start="$(nz_proc_start_time "$pid")"
  NZ_SESSION="$session" nz_ledger_append process "$pid" "$start" "$pid" "sleep 600" "$(date +%s)" Owned
}

# Record <session> as live, then let its owner process die: the sidecar is
# present with a dead pid, the only thing that makes a session "dead".
dead_sidecar() {
  local session="$1" owner
  owner="$(start_group_proc)"
  NZ_SESSION="$session" NZ_SESSION_PID="$owner" nz_session_record
  kill "$owner"
  wait_gone "$owner"
}

# Wait (max 5 s) until the process is gone.
wait_gone() {
  local i=0
  while alive "$1" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$1"
}

@test "sweep cleans the Ledger of a crashed session and removes it" {
  local leak
  leak="$(start_group_proc)"
  ledger_entry crashed "$leak"
  dead_sidecar crashed
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  wait_gone "$leak"
  [ ! -e "$LDIR/crashed.tsv" ]
}

@test "sweep skips a session with no sidecar (unknown, not dead): nothing killed, Ledger kept" {
  local leak
  leak="$(start_group_proc)"
  ledger_entry no-sidecar "$leak"
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  alive "$leak"
  [ -s "$LDIR/no-sidecar.tsv" ]
}

@test "sweep cleans a session whose recorded owner process has died" {
  local leak owner
  leak="$(start_group_proc)"
  owner="$(start_group_proc)"
  ledger_entry gone-owner "$leak"
  NZ_SESSION=gone-owner NZ_SESSION_PID="$owner" run "$NZ" sweep
  [ "$status" -eq 0 ]
  alive "$leak"
  kill "$owner"
  wait_gone "$owner"
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  wait_gone "$leak"
  [ ! -e "$LDIR/gone-owner.tsv" ]
  [ ! -e "$LDIR/gone-owner.session" ]
}

@test "sweep leaves the Ledger of a live session alone" {
  local leak owner
  leak="$(start_group_proc)"
  owner="$(start_group_proc)"
  ledger_entry live "$leak"
  NZ_SESSION=live NZ_SESSION_PID="$owner" run "$NZ" sweep
  [ "$status" -eq 0 ]
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  alive "$leak"
  [ -s "$LDIR/live.tsv" ]
}

@test "sweep never kills a Decoy started outside nz" {
  local leak decoy
  leak="$(start_group_proc)"
  decoy="$(start_group_proc)"
  ledger_entry crashed "$leak"
  dead_sidecar crashed
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  wait_gone "$leak"
  alive "$decoy"
}

@test "sweep does not kill a reused pid: wrong start time drops the entry" {
  local bystander
  bystander="$(start_group_proc)"
  ledger_entry crashed "$bystander" "Thu Jan  1 00:00:00 1970"
  dead_sidecar crashed
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  [[ "$output" == *"different start time"* ]]
  alive "$bystander"
  [ ! -e "$LDIR/crashed.tsv" ]
}

@test "sweep records the current session as live in a 0600 sidecar" {
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  local f="$LDIR/$NZ_SESSION.session"
  [ -f "$f" ]
  case "$(uname)" in
    Darwin) [ "$(stat -f %Lp "$f")" = "600" ] ;;
    *) [ "$(stat -c %a "$f")" = "600" ] ;;
  esac
}

@test "sweep refuses a Ledger dir that others can write" {
  mkdir -p "$LDIR"
  chmod 0777 "$LDIR"
  run "$NZ" sweep
  [ "$status" -ne 0 ]
}

@test "sweep skips a session whose sidecar is a symlink and kills nothing" {
  local leak
  leak="$(start_group_proc)"
  ledger_entry odd "$leak"
  ln -s /nonexistent "$LDIR/odd.session"
  run "$NZ" sweep
  alive "$leak"
  [ -s "$LDIR/odd.tsv" ]
}

@test "sweep keeps a dead session's Ledger lines that are not Owned processes" {
  local leak
  leak="$(start_group_proc)"
  ledger_entry crashed "$leak"
  NZ_SESSION=crashed nz_ledger_append process 1 x 1 "kept thing" "$(date +%s)" Kept
  dead_sidecar crashed
  run "$NZ" sweep
  [ "$status" -eq 0 ]
  wait_gone "$leak"
  [ -s "$LDIR/crashed.tsv" ]
  grep -q "Kept" "$LDIR/crashed.tsv"
}
