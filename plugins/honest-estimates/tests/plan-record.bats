#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  export EST_PROJECT="demo"
  # Create the Track record through the CLI, then seed done entries into it:
  # its tab-separated format is a public interface (ADR 0011).
  printf 'Seed\tHuman\t1h\n' | "$EST" plan >/dev/null
}

teardown() {
  teardown_state_dir
}

# seed <project> <tag> <size> <actual...>: append done entries.
seed() {
  local project="$1" tag="$2" size="$3" actual
  shift 3
  for actual in "$@"; do
    printf '1\t%s\tpast task\t%s\t%s\t15\t45\t%s\tdefault, not measured\t1\tdone\n' \
      "$project" "$tag" "$size" "$actual" >> "$XDG_STATE_HOME/honest-estimates/record.tsv"
  done
}

plan_line() {
  printf 'New task\tAgent\t%s\n' "$1" | "$EST" plan | grep '^Agent '
}

@test "with 5 measured tasks of a size the range comes from the Track record" {
  seed demo Agent S 12 10 40 16 14
  run plan_line S
  [ "$output" = "Agent  10 min to 40 min   New task  (record, 5 tasks)" ]
}

@test "with 4 measured tasks the default is still used" {
  seed demo Agent S 12 10 40 16
  run plan_line S
  [[ "$output" == *"15 min to 45 min"*"(default, not measured)" ]] || false
}

@test "tasks from every project count; other sizes and tags don't" {
  seed demo Agent S 20 20
  seed other Agent S 30 30 30
  seed demo Agent M 500 500 500
  seed demo Human S 900 900
  run plan_line S
  [ "$output" = "Agent  20 min to 30 min   New task  (record, 5 tasks)" ]
}

@test "only the last 20 tasks count, and the range is their middle 80%" {
  seed demo Agent S 1000 1000 1000 1000 1000
  seed demo Agent S 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29
  run plan_line S
  [ "$output" = "Agent  11 min to 28 min   New task  (record, 20 tasks)" ]
}

@test "est log closes a Human task with its real time and reports it" {
  printf 'Review\tHuman\t1h\tguess\n' | "$EST" plan >/dev/null
  run "$EST" log Review 90min
  [ "$status" -eq 0 ]
  [[ "$output" == *"took 1 h 30 m"* ]] || false
  grep -q '	Review	Human	-	60	60	90	logged	-	done$' "$XDG_STATE_HOME/honest-estimates/record.tsv"
  run "$EST" report --quiet
  [ "$output" = "honest-estimates: miss: Review: estimated 1 h, took 1 h 30 m" ]
}

@test "est log takes a source" {
  printf 'Permit\tWait\t6-10 weeks\tcity site\n' | "$EST" plan >/dev/null
  run "$EST" log Permit 8w --source "city letter"
  [ "$status" -eq 0 ]
  grep -q '	Permit	Wait	-	60480	100800	80640	city letter	-	done$' "$XDG_STATE_HOME/honest-estimates/record.tsv"
}

@test "est log refuses Agent tasks, unknown tasks and bad durations" {
  printf 'Login\tAgent\tS\nReview\tHuman\t1h\n' | "$EST" plan >/dev/null
  run --separate-stderr "$EST" log Login 20min
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"hooks"* ]] || false
  run --separate-stderr "$EST" log Nope 1h
  [ "$status" -eq 1 ]
  run --separate-stderr "$EST" log Review soon
  [ "$status" -eq 1 ]
  run "$EST" log Review
  [ "$status" -eq 2 ]
}
