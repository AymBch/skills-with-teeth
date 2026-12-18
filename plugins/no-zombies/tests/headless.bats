#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOKS="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)"
FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/claude" && pwd)"

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  unset NZ_MODE CLAUDE_CODE_ENTRYPOINT
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
  SESSION="$(sed -n 's/.*"session_id":"\([^"]*\)".*/\1/p' "$FIXTURES/Stop.json")"
}

teardown() {
  kill_tracked
}

alive() {
  kill -0 "$1" 2>/dev/null
}

wait_gone() {
  local i=0
  while alive "$1" && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! alive "$1"
}

# Start a tracked process in its own process group, outside nz.
start_group_proc() {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

# Record <pid> as an Owned process of the fixture session.
own() {
  NZ_SESSION="$SESSION" nz_ledger_append process "$1" "$(nz_proc_start_time "$1")" "$1" "sleep 600" "$(date +%s)" Owned
}

@test "entrypoint decides the mode" {
  local v
  for v in sdk-cli sdk-ts sdk-py claude-code-github-action; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$NZ" mode
    [ "$status" -eq 0 ]
    [ "$output" = headless ]
  done
  for v in cli claude-vscode some-future-value ""; do
    CLAUDE_CODE_ENTRYPOINT="$v" run "$NZ" mode
    [ "$status" -eq 0 ]
    [ "$output" = interactive ]
  done
  run "$NZ" mode
  [ "$output" = interactive ]
}

@test "override beats the signal" {
  NZ_MODE=interactive CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$NZ" mode
  [ "$output" = interactive ]
  NZ_MODE=headless CLAUDE_CODE_ENTRYPOINT=cli run "$NZ" mode
  [ "$output" = headless ]
  NZ_MODE=headless run "$NZ" mode
  [ "$output" = headless ]
}

@test "bad override is interactive" {
  NZ_MODE=banana CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$NZ" mode
  [ "$status" -eq 0 ]
  [ "$output" = interactive ]
}

@test "headless Stop is silent" {
  local pid
  pid="$(start_group_proc)"
  own "$pid"
  CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/stop.sh" < "$FIXTURES/Stop.json"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  alive "$pid"
}

@test "interactive Stop is unchanged" {
  local pid
  pid="$(start_group_proc)"
  own "$pid"
  CLAUDE_CODE_ENTRYPOINT=cli run "$HOOKS/stop.sh" < "$FIXTURES/Stop.json"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == '{"systemMessage":"no-zombies: 1 Owned'*'"}' ]]
}

@test "headless session end cleans only Owned" {
  local owned decoy suspect
  owned="$(start_group_proc)"
  suspect="$(start_group_proc)"
  decoy="$(start_group_proc)"
  own "$owned"
  NZ_SESSION="$SESSION" nz_ledger_append process "$suspect" "$(nz_proc_start_time "$suspect")" "$suspect" "sleep 600" "$(date +%s)" Suspect
  CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/session-end.sh" < "$FIXTURES/SessionEnd.json"
  [ "$status" -eq 0 ]
  wait_gone "$owned"
  alive "$suspect"
  alive "$decoy"
}

@test "other hosts ignore the mode" {
  local pid host
  pid="$(start_group_proc)"
  own "$pid"
  for host in codex copilot; do
    CLAUDE_CODE_ENTRYPOINT=cli run "$HOOKS/stop.sh" "$host" < "$FIXTURES/Stop.json"
    local before="$output"
    CLAUDE_CODE_ENTRYPOINT=sdk-cli run "$HOOKS/stop.sh" "$host" < "$FIXTURES/Stop.json"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
    [ "$output" = "$before" ]
  done
}
