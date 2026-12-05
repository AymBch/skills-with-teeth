#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
}

teardown() {
  teardown_state_dir
}

@test "plugin metadata files are valid JSON" {
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle"
  local repo_root
  repo_root="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  python3 -m json.tool "$repo_root/.claude-plugin/marketplace.json" >/dev/null
  python3 -m json.tool "$repo_root/plugins/honest-estimates/.claude-plugin/plugin.json" >/dev/null
}

@test "est doctor prints bash version, tools and Track record path" {
  run "$EST" doctor
  [ "$status" -eq 0 ]

  grep -q '^bash: ' <<< "$output"

  local tool
  for tool in awk date; do
    grep -Eq "^${tool}: [^ ]+$" <<< "$output"
  done

  grep -Fx "track record: ${XDG_STATE_HOME}/honest-estimates/record.tsv" <<< "$output"
  grep -q '^now: ' <<< "$output"
}

@test "est with no args prints usage to stderr and exits 2" {
  run --separate-stderr "$EST"
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
}

@test "est with an unknown flag prints usage to stderr and exits 2" {
  run --separate-stderr "$EST" --bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
}

@test "est with an unknown subcommand prints usage to stderr and exits 2" {
  run --separate-stderr "$EST" bogus
  [ "$status" -eq 2 ]
  [[ "$stderr" == *"usage"* ]] || false
}

@test "EST_NOW overrides the clock in est doctor" {
  export EST_NOW="20011231235959"
  run "$EST" doctor
  [ "$status" -eq 0 ]
  grep -Fx "now: 20011231235959" <<< "$output"
}

@test "state dir is a temp dir and is removed in teardown" {
  local dir="$XDG_STATE_HOME"
  [ -n "$dir" ]
  [ -d "$dir" ]
  [[ "$dir" == "${TMPDIR:-/tmp}/"* ]] || false
  teardown_state_dir
  [ ! -e "$dir" ]
}
