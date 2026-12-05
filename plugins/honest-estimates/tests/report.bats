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

# work <task> <seconds>: run one measured turn of that length on a task.
work() {
  EST_NOW=0 "$EST" start "$1" >/dev/null
  EST_NOW=0 "$EST" tick work --session s1
  EST_NOW="$2" "$EST" tick idle --session s1
  EST_NOW="$2" "$EST" done "$1" >/dev/null
}

@test "report --quiet is silent when nothing was closed" {
  run "$EST" report --quiet
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a task closed in range is shown once" {
  work "Login screen" 1500
  run "$EST" report --quiet
  [ "$output" = "honest-estimates: Login screen: estimated 15 min to 45 min, took 25 min, in range" ]
  run "$EST" report --quiet
  [ -z "$output" ]
}

@test "a task outside its range is flagged as a miss" {
  work "Login screen" 3600
  run "$EST" report --quiet
  [ "$output" = "honest-estimates: miss: Login screen: estimated 15 min to 45 min, took 1 h" ]
}

@test "tasks closed in another project are not shown here" {
  work "Login screen" 1500
  run env EST_PROJECT=other "$EST" report --quiet
  [ -z "$output" ]
}

@test "a logged failure is shown once by report --quiet" {
  run "$EST" fail "check exited 3"
  [ "$status" -eq 0 ]
  run "$EST" report --quiet
  [ "$output" = "honest-estimates: failed open: check exited 3" ]
  run "$EST" report --quiet
  [ -z "$output" ]
}

@test "est report lists the Track record and the hit rate" {
  work "Login screen" 1500
  work "Sync engine" 9000
  run "$EST" report
  [ "$status" -eq 0 ]
  grep -E '^done +Agent +Login screen +15 min to 45 min +25 min +in range +default, not measured +demo$' <<< "$output"
  grep -E '^done +Agent +Sync engine +45 min to 2 h +2 h 30 m +miss' <<< "$output"
  grep -E '^open +Human +Review +1 h +- ' <<< "$output"
  grep -Fx 'Hit rate: 1 of 2 done tasks in range (50%)' <<< "$output"
}

@test "est report names the active task" {
  EST_NOW=0 "$EST" start "Login screen" >/dev/null
  run "$EST" report
  grep -Fx 'Active: Login screen (demo)' <<< "$output"
}
