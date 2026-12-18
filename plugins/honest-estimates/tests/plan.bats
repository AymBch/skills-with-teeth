#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
}

teardown() {
  teardown_state_dir
}

record() {
  grep -v '^#' "$XDG_STATE_HOME/honest-estimates/record.tsv"
}

@test "Agent tasks use the shipped defaults when there is no Track record" {
  run "$EST" plan < <(printf 'Login screen\tAgent\tS\nSettings page\tAgent\tM\nSync engine\tAgent\tL\n')
  [ "$status" -eq 0 ]
  grep -Fx '[est plan] project: demo' <<< "$output"
  grep -F 'Agent  15 min to 45 min' <<< "$output" | grep -Fq 'Login screen  (default, not measured)'
  grep -F 'Agent  45 min to 2 h' <<< "$output" | grep -Fq 'Settings page'
  grep -F 'Agent  2 h to 5 h' <<< "$output" | grep -Fq 'Sync engine'
}

@test "Human and Wait tasks keep their range and source; no source is a guess" {
  run "$EST" plan < <(printf 'Review the app\tHuman\t1-2h\nApp store review\tWait\t1d-3d\tstore guidelines\nFoundation\tHuman\t2–3 weeks\n')
  [ "$status" -eq 0 ]
  grep -F 'Human  1 h to 2 h' <<< "$output" | grep -Fq 'Review the app  (guess)'
  grep -F 'Wait   1 d to 3 d' <<< "$output" | grep -Fq 'App store review  (store guidelines)'
  grep -F 'Human  2 w to 3 w' <<< "$output" | grep -Fq 'Foundation  (guess)'
}

@test "totals are given per tag as ranges, Wait not overlapped" {
  run "$EST" plan < <(printf 'A\tAgent\tS\nB\tAgent\tM\nC\tHuman\t1h-2h\tlogged\nD\tWait\t2d\tcity site\nE\tWait\t1d-2d\tquote\n')
  [ "$status" -eq 0 ]
  grep -Fx 'Total  Agent 1 h to 2 h 45 m, Human 1 h to 2 h, Wait 3 d to 4 d' <<< "$output"
}

@test "an Agent task with no size is refused and nothing is written" {
  run --separate-stderr "$EST" plan < <(printf 'Login screen\tAgent\tS\nSync engine\tAgent\n')
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"line 2"* ]] || false
  [ ! -s "$XDG_STATE_HOME/honest-estimates/record.tsv" ] || [ -z "$(record)" ]
}

@test "an unknown tag or a bad range is refused with the line number" {
  run --separate-stderr "$EST" plan < <(printf 'A\tRobot\tS\n')
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"line 1"* ]] || false

  run --separate-stderr "$EST" plan < <(printf 'A\tAgent\tS\nB\tHuman\t4h-2h\n')
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"line 2"* ]] || false

  run --separate-stderr "$EST" plan < <(printf 'A\tWait\tsoon\n')
  [ "$status" -eq 1 ]
}

@test "empty input is refused" {
  run --separate-stderr "$EST" plan < /dev/null
  [ "$status" -eq 1 ]
}

@test "each task is saved as an open entry in a private Track record" {
  run "$EST" plan < <(printf 'Login screen\tAgent\tS\nApp store review\tWait\t1d-3d\tstore guidelines\n')
  [ "$status" -eq 0 ]
  local dir="$XDG_STATE_HOME/honest-estimates"
  [[ "$(ls -ld "$dir")" == drwx------* ]] || false
  [ "$(record | wc -l | tr -d ' ')" -eq 2 ]
  record | grep -q "^1000000000	demo	Login screen	Agent	S	15	45	-	default, not measured	0	open	interactive$"
  record | grep -q "^1000000000	demo	App store review	Wait	-	1440	4320	-	store guidelines	0	open	interactive$"
}

@test "planning a task again replaces its open entry" {
  "$EST" plan < <(printf 'Login screen\tAgent\tS\n') >/dev/null
  "$EST" plan < <(printf 'Login screen\tAgent\tM\n') >/dev/null
  [ "$(record | wc -l | tr -d ' ')" -eq 1 ]
  record | grep -q '	Login screen	Agent	M	45	120	'
}

@test "a Track record dir that others can write is refused" {
  mkdir -p "$XDG_STATE_HOME/honest-estimates"
  chmod 777 "$XDG_STATE_HOME/honest-estimates"
  run --separate-stderr "$EST" plan < <(printf 'A\tAgent\tS\n')
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"others can write"* ]] || false
}

@test "both ends of a range use the high end's unit, and weeks last up to 13" {
  run "$EST" plan < <(printf 'Permit\tWait\t6-10 weeks\tcity site\nFrame\tHuman\t3-5w\tquote\nShip\tWait\t1d-2w\nBuild\tHuman\t3-6 months\n')
  [ "$status" -eq 0 ]
  grep -F 'Wait   6 w to 10 w' <<< "$output" | grep -Fq 'Permit'
  grep -F 'Human  3 w to 5 w' <<< "$output" | grep -Fq 'Frame'
  grep -F 'Wait   1 d to 2 w' <<< "$output" | grep -Fq 'Ship'
  grep -F 'Human  3 mo to 6 mo' <<< "$output" | grep -Fq 'Build'
}
