#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  NOW=1700000000
  DAY=86400
}

teardown() {
  teardown_state_dir
}

# put <days-ago> <status>: write one row through hw check at that fake time.
put() {
  local reply
  case "$2" in
    blocked) reply='Now run `make deploy` and tell me the output.' ;;
    tagged) reply='[you · needs-approval] deploy to production' ;;
    suspicious) reply='[you · needs-approval] tidy the notes' ;;
    unsure) reply='let me know if it works' ;;
    clean) reply='All done.' ;;
  esac
  HW_NOW=$((NOW - $1 * DAY)) "$HW" check <<<"$reply" >/dev/null || true
}

@test "rates per 100 replies" {
  put 1 blocked
  put 1 tagged
  put 1 clean
  put 2 clean
  put 20 blocked
  put 20 clean
  put 20 clean
  put 20 clean
  put 45 blocked
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  [[ "$output" =~ 7\ days\ +4\ +2\ +50\.0\  ]]
  [[ "$output" =~ 30\ days\ +8\ +3\ +37\.5\  ]]
  [[ "$output" == *"Status (30 days): blocked 2, tagged 1, unsure 0, suspicious 0, exempt 0, clean 5"* ]]
  [[ "$output" == *"Reasons (30 days): needs-approval 1"* ]]
}

@test "unsure is not in the rate" {
  put 1 clean
  put 1 unsure
  put 1 unsure
  put 1 suspicious
  put 1 blocked
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  [[ "$output" =~ 7\ days\ +5\ +1\ +20\.0\ +2\ +1\ +0 ]]
  [[ "$output" == *"Top unsure patterns (30 days): verify-handoff 2"* ]]
}

@test "the five most common unsure patterns are listed, most common first" {
  local n=0 label i
  mkdir -p "$XDG_STATE_HOME/no-homework"
  for label in six five four three two one; do
    n=$((n + 1))
    for ((i = 0; i < n; i++)); do
      printf '2023-11-14\tdemo\tunsure\t\t%s\tx\n' "$label" >>"$XDG_STATE_HOME/no-homework/handoffs.tsv"
    done
  done
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  grep -Fxq 'Top unsure patterns (30 days): one 6, two 5, three 4, four 3, five 2' <<<"$output"
}

@test "a soft offer shows among the unsure patterns" {
  HW_NOW=$NOW "$HW" check <<<'You can run `make` to build.'
  HW_NOW=$NOW run "$HW" report
  grep -Fxq 'Top unsure patterns (30 days): you-can-run 1' <<<"$output"
}

@test "empty report" {
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  [ "$output" = "no replies checked yet" ]
}
