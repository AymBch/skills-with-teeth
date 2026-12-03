#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

teardown() {
  kill_tracked
}

@test "plugin metadata files are valid JSON" {
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle"
  local repo_root
  repo_root="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  python3 -m json.tool "$repo_root/.claude-plugin/marketplace.json" >/dev/null
  python3 -m json.tool "$repo_root/plugins/no-zombies/.claude-plugin/plugin.json" >/dev/null
}

@test "nz doctor prints bash version, tool paths and Ledger dir" {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  run "$NZ" doctor
  [ "$status" -eq 0 ]

  grep -q '^bash: ' <<< "$output"

  local tool
  for tool in ps lsof kill docker; do
    grep -Eq "^${tool}: [^ ]+$" <<< "$output"
  done

  grep -Fx "ledger dir: ${XDG_STATE_HOME}/no-zombies" <<< "$output"
}

@test "nz with no args prints usage to stderr and exits 2" {
  run --separate-stderr "$NZ"
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]]
}

@test "nz with an unknown flag prints usage to stderr and exits 2" {
  run --separate-stderr "$NZ" --bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]]
}

@test "nz with an unknown subcommand prints usage to stderr and exits 2" {
  run --separate-stderr "$NZ" run
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]]
}

@test "a Decoy started directly is alive, then gone after kill_tracked" {
  local decoy_pid
  decoy_pid="$(start_decoy)"

  kill -0 "$decoy_pid" 2>/dev/null

  kill_tracked

  local i
  for i in {1..10}; do
    kill -0 "$decoy_pid" 2>/dev/null || break
    sleep 0.2
  done
  ! kill -0 "$decoy_pid" 2>/dev/null
}
