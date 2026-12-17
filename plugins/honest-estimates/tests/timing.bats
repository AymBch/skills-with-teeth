#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  printf 'Login screen\tAgent\tS\nSync engine\tAgent\tM\nReview\tHuman\t1h\n' | "$EST" plan >/dev/null
}

teardown() {
  teardown_state_dir
}

# at <epoch> <est args...>: run est with the fake clock at that time.
at() {
  local t="$1"
  shift
  EST_NOW="$t" "$EST" "$@"
}

entry() {
  grep -v '^#' "$XDG_STATE_HOME/honest-estimates/record.tsv" | grep "	$1	"
}

@test "start marks an open Agent task; unknown and Human tasks are refused" {
  run --separate-stderr at 1000 start "Nope"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"est plan"* ]] || false

  run --separate-stderr at 1000 start "Review"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"est log"* ]] || false

  run at 1000 start "Login screen"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Login screen"* ]] || false
}

@test "a second task can't start while one is active in the project" {
  at 1000 start "Login screen" >/dev/null
  run --separate-stderr at 1100 start "Sync engine"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"est done Login screen"* ]] || false
}

@test "tick with no active task does nothing and exits 0" {
  run at 1000 tick work --session s1
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  at 1000 start "Login screen" >/dev/null
  at 1600 tick idle --session s1
  at 2000 done "Login screen" >/dev/null
  entry "Login screen" | grep -q '	10	default, not measured	1	done	[a-z]*$'
}

@test "tick refuses an unknown event or a missing session" {
  run at 1000 tick nap --session s1
  [ "$status" -eq 2 ]
  run at 1000 tick work
  [ "$status" -eq 2 ]
}

@test "Agent time counts work to idle and skips the wait for the user" {
  at 1000 start "Login screen" >/dev/null
  at 1600 tick idle --session s1
  at 5000 tick work --session s1
  at 5900 tick idle --session s1
  run at 9000 done "Login screen"
  [ "$status" -eq 0 ]
  [[ "$output" == *"took 25 min"* ]] || false
  entry "Login screen" | grep -q '	15	45	25	default, not measured	1	done	[a-z]*$'
}

@test "parallel sessions on one task are merged, not added" {
  at 0 start "Sync engine" >/dev/null
  at 1000 tick work --session s1
  at 2800 tick work --session s2
  at 4600 tick idle --session s1
  at 6400 tick idle --session s2
  at 7000 done "Sync engine" >/dev/null
  entry "Sync engine" | grep -q '	90	default, not measured	2	done	[a-z]*$'
}

@test "work with no closing tick ends at done; a lone end tick counts nothing" {
  at 0 start "Login screen" >/dev/null
  at 100 tick end --session idle-session
  at 600 tick work --session s1
  at 1800 done "Login screen" >/dev/null
  entry "Login screen" | grep -q '	20	default, not measured	1	done	[a-z]*$'
}

@test "done needs the active task and frees the project for the next one" {
  run --separate-stderr at 1000 done "Login screen"
  [ "$status" -eq 1 ]

  at 1000 start "Login screen" >/dev/null
  at 1600 done "Login screen" >/dev/null
  run at 1700 start "Sync engine"
  [ "$status" -eq 0 ]
}

@test "a task started and done within one reply counts the time between them" {
  at 1000 start "Login screen" >/dev/null
  at 1600 done "Login screen" >/dev/null
  entry "Login screen" | grep -q '	10	default, not measured	1	done	[a-z]*$'
}
