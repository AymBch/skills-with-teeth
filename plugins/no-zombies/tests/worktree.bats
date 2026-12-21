#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="wt-session-$$"
  export NZ_NETSTAT_FILE="$BATS_TEST_TMPDIR/empty"
  : > "$NZ_NETSTAT_FILE"
  REPO="$BATS_TEST_TMPDIR/repo"
  git init -q "$REPO"
  git -C "$REPO" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}

@test "a worktree made through nz run is reported" {
  cd "$REPO"
  run "$NZ" run -- git worktree add -q ../wt1
  [ "$status" -eq 0 ]
  run "$NZ" report
  [[ "$output" == *"Worktree: $BATS_TEST_TMPDIR/repo/../wt1"* ]]
  run "$NZ" report --quiet
  [[ "$output" == *"1 worktree"* ]]
}

@test "a worktree is still there after clean and still reported" {
  cd "$REPO"
  "$NZ" run -- git worktree add -q -b feat ../wt2
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ -d "$BATS_TEST_TMPDIR/wt2" ]
  run "$NZ" report
  [[ "$output" == *"Worktree: "*"/wt2"* ]]
}

@test "other git commands record nothing" {
  cd "$REPO"
  "$NZ" run -- git status
  run "$NZ" report
  [[ "$output" != *"Worktree:"* ]]
}

@test "a failed worktree add records nothing" {
  cd "$REPO"
  run "$NZ" run -- git worktree add -q ../wt3 no-such-branch
  [ "$status" -ne 0 ]
  run "$NZ" report
  [[ "$output" != *"Worktree:"* ]]
}

@test "a worktree whose Ledger line has an empty field is reported" {
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  local wt="$BATS_TEST_TMPDIR/wt4"
  git -C "$REPO" worktree add -q "$wt"
  # An empty start field, as a hand-edited or older Ledger may hold.
  nz_ledger_append worktree - "" - "$wt" "$(date +%s)" Owned
  run "$NZ" report
  [[ "$output" == *"Worktree: $wt (never deleted)"* ]]
}
