#!/usr/bin/env bats

# The Ledger in another directory: the kit gives each job its own Ledger by
# pointing XDG_STATE_HOME elsewhere. Identity must still be proven there.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  # A dir that is not the default Ledger location.
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/job-state/nested"
  export NZ_SESSION="ledger-dir-session-$$"
  unset NZ_FAIL_OPEN
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
}

# Kill only what this test created, even when it failed.
teardown() {
  local f pid
  for f in "$WORK"/*.pid; do
    [ -f "$f" ] || continue
    pid="$(cut -d' ' -f1 "$f")"
    safe_pid "$pid" || continue
    kill -KILL "$pid" 2>/dev/null || true
  done
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

@test "proves identity with the Ledger in another dir" {
  [ "$XDG_STATE_HOME" != "$HOME/.local/state" ]
  local decoy
  decoy="$(start_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"

  # Leak fixture: a background sleep that outlives the command run by nz.
  run "$NZ" run -- bash -c "sleep 600 >/dev/null 2>&1 3>&- & echo \$! > '$WORK/leak.pid'"
  [ "$status" -eq 0 ]
  local leak
  leak="$(cat "$WORK/leak.pid")"
  alive "$leak"

  # The Ledger lives under the chosen dir, and holds the session's entries.
  local ledger="$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  [ -f "$ledger" ]
  grep -q "^process"$'\t' "$ledger"

  run "$NZ" clean
  [ "$status" -eq 0 ]
  run ! alive "$leak"
  alive "$decoy"
}

@test "a reused PID is not Owned in another dir" {
  local decoy
  decoy="$(start_decoy)"
  echo "$decoy" > "$WORK/decoy.pid"
  nz_ledger_append process "$decoy" "Mon Jan  1 00:00:00 2001" "$decoy" "old command" 1000000000 Owned
  [ -f "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv" ]

  run "$NZ" clean
  [ "$status" -eq 0 ]
  alive "$decoy"
  [ -z "$(nz_ledger_read)" ]
}
