#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  NOW=1700000000
  DAY=86400
  DIR="$XDG_STATE_HOME/no-homework"
}

teardown() {
  teardown_state_dir
}

put() {
  local reply
  case "$2" in
    blocked) reply='Now run `make deploy` and tell me the output.' ;;
    clean) reply='All done.' ;;
  esac
  HW_NOW=$((NOW - $1 * DAY)) "$HW" check <<<"$reply" >/dev/null || true
}

# The rate lines of a report, without the errors section.
rate_lines() {
  printf '%s\n' "$1" | grep -E '^(30 days|Status|Reasons)'
}

@test "roll-up keeps the 30-day rate" {
  # NOW is 2023-11-14. Seed rows 45, 40, 29, 3 and 2 days old by hand, so no
  # check has rolled anything yet.
  mkdir -p "$DIR"
  printf '%s\n' \
    "2023-09-30	p	blocked		shell-handoff	x" \
    "2023-10-05	p	clean			" \
    "2023-10-16	p	blocked		shell-handoff	x" \
    "2023-11-11	p	clean			" \
    "2023-11-12	p	clean			" >"$DIR/handoffs.tsv"
  HW_NOW=$NOW run "$HW" report
  before="$(rate_lines "$output")"
  [[ "$before" =~ 30\ days\ +3\ +1\ +33\.3 ]]
  [ ! -f "$DIR/daily.tsv" ]
  # roll-up runs on the next check; make it add no row of its own by using
  # a reply that is exempt-free and then comparing against the added clean row.
  HW_NOW=$NOW "$HW" check <<<'All done.'
  [ -f "$DIR/daily.tsv" ]
  grep -q '^2023-09-' "$DIR/daily.tsv"
  run grep -c '^2023-09-' "$DIR/handoffs.tsv"
  [ "$output" = "0" ]
  HW_NOW=$NOW run "$HW" report
  after="$(rate_lines "$output")"
  # one clean row was added by the check above: 4 replies, 1 handoff
  [[ "$after" =~ 30\ days\ +4\ +1\ +25\.0 ]]
  [[ "$after" == *"blocked 1, tagged 0, unsure 0, suspicious 0, exempt 0, clean 3"* ]]
}

@test "roll-up counts old days in daily.tsv and the 30-day window still reads them" {
  # A row exactly 30 days old is inside the window; one 31 days old is rolled.
  put 31 blocked
  put 30 blocked
  put 0 clean
  HW_NOW=$NOW "$HW" check <<<'All done.'
  [ "$(wc -l <"$DIR/daily.tsv" | tr -d ' ')" = "1" ]
  HW_NOW=$NOW run "$HW" report
  [[ "$output" =~ 30\ days\ +3\ +1\ +33\.3 ]]
}

@test "broken log fails open and shows in report" {
  mkdir -p "$DIR"
  mkdir "$DIR/handoffs.tsv"
  HW_NOW=$NOW run "$HW" check <<<'Now run `make deploy` and tell me the output.'
  [ "$status" -eq 1 ]
  [[ "$output" == *"hands a step"* ]]
  HW_NOW=$NOW run "$HW" check <<<'All done.'
  [ "$status" -eq 0 ]
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Errors:"* ]]
  [[ "$output" == *"cannot write the Handoff log"* ]]
}

@test "unparsable rows fail open and show in report" {
  mkdir -p "$DIR"
  printf 'garbage\nnot a row at all\n' >"$DIR/handoffs.tsv"
  HW_NOW=$NOW run "$HW" check <<<'All done.'
  [ "$status" -eq 0 ]
  HW_NOW=$NOW run "$HW" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Errors:"* ]]
  [[ "$output" == *"unreadable"* ]]
}
