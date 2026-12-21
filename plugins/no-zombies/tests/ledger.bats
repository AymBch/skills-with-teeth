#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="test-session-$$"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
}

ledger_file() {
  printf '%s\n' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
}

# Print "<uid> <octal-mode>" of a path on BSD and GNU stat alike.
stat_owner_mode() {
  stat -c '%u %a' "$1" 2>/dev/null || stat -f '%u %Lp' "$1"
}

@test "append then read returns identical fields, command with tabs and newlines round-trips" {
  local cmd
  cmd="$(printf 'run\tthis \\\nnow & "done"')"

  nz_ledger_append process 4242 1700000001 4242 "$cmd" 1700000000 Owned

  local line
  line="$(nz_ledger_read)"
  [ "$(printf '%s\n' "$line" | wc -l | tr -d ' ')" = "1" ]

  local kind pid start pgid stored_cmd time state
  IFS=$'\t' read -r kind pid start pgid stored_cmd time state <<< "$line"

  [ "$kind" = "process" ]
  [ "$pid" = "4242" ]
  [ "$start" = "1700000001" ]
  [ "$pgid" = "4242" ]
  [ "$time" = "1700000000" ]
  [ "$state" = "Owned" ]

  # The stored field carries no literal tab or newline.
  [[ "$stored_cmd" != *$'\t'* ]]
  [[ "$stored_cmd" != *$'\n'* ]]

  [ "$(nz_ledger_unescape "$stored_cmd")" = "$cmd" ]
}

@test "a command with a raw \\037 is stored without it and round-trips" {
  local cmd=$'a\037b \\u c\037'

  nz_ledger_append process 4242 1700000001 4242 "$cmd" 1700000000 Owned

  local line stored_cmd
  line="$(nz_ledger_read)"
  [[ "$line" != *$'\037'* ]]
  IFS=$'\t' read -r _ _ _ _ stored_cmd _ _ <<< "$line"
  [ "$(nz_ledger_unescape "$stored_cmd")" = "$cmd" ]
}

@test "perms refused: group-writable Ledger dir, nothing written" {
  mkdir -p "$XDG_STATE_HOME/no-zombies"
  chmod 0770 "$XDG_STATE_HOME/no-zombies"

  run nz_ledger_append process 1 2 3 "cmd" 4 Owned
  [ "$status" -ne 0 ]
  [[ "$output" == *"writable by group or others"* ]]
  [ ! -e "$(ledger_file)" ]
}

@test "perms refused: other-writable Ledger dir, nothing written" {
  mkdir -p "$XDG_STATE_HOME/no-zombies"
  chmod 0702 "$XDG_STATE_HOME/no-zombies"

  run nz_ledger_append process 1 2 3 "cmd" 4 Owned
  [ "$status" -ne 0 ]
  [ ! -e "$(ledger_file)" ]
}

@test "perms refused: group-writable Ledger file, nothing appended" {
  nz_ledger_append process 1 2 3 "first" 4 Owned
  chmod 0660 "$(ledger_file)"
  local before
  before="$(cat "$(ledger_file)")"

  run nz_ledger_append process 5 6 7 "second" 8 Owned
  [ "$status" -ne 0 ]
  [ "$(cat "$(ledger_file)")" = "$before" ]

  run nz_ledger_read
  [ "$status" -ne 0 ]
}

@test "perms refused: Ledger dir that is a symlink, nothing written" {
  mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
  chmod 0700 "$BATS_TEST_TMPDIR/elsewhere"
  mkdir -p "$XDG_STATE_HOME"
  ln -s "$BATS_TEST_TMPDIR/elsewhere" "$XDG_STATE_HOME/no-zombies"

  run nz_ledger_append process 1 2 3 "cmd" 4 Owned
  [ "$status" -ne 0 ]
  [[ "$output" == *"symlink"* ]]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/elsewhere")" ]
}

@test "perms refused: Ledger file that is a symlink, target untouched" {
  mkdir -p "$XDG_STATE_HOME/no-zombies"
  chmod 0700 "$XDG_STATE_HOME/no-zombies"
  : > "$BATS_TEST_TMPDIR/target"
  chmod 0600 "$BATS_TEST_TMPDIR/target"
  ln -s "$BATS_TEST_TMPDIR/target" "$(ledger_file)"

  run nz_ledger_append process 1 2 3 "cmd" 4 Owned
  [ "$status" -ne 0 ]
  [ ! -s "$BATS_TEST_TMPDIR/target" ]
}

@test "a new Ledger dir is created 0700 and its file 0600" {
  nz_ledger_append process 1 2 3 "cmd" 4 Owned
  [ "$(stat_owner_mode "$XDG_STATE_HOME/no-zombies" | cut -d' ' -f2)" = "700" ]
  [ "$(stat_owner_mode "$(ledger_file)" | cut -d' ' -f2)" = "600" ]
}

@test "perms refused: Ledger dir owned by another user" {
  skip "needs a second user or root to chown; not feasible in CI"
}
