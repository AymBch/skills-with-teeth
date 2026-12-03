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
