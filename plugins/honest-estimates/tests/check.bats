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

check() {
  printf '%b\n' "$1" | "$EST" check
}

@test "an estimate in weeks with no breakdown breaks the rule" {
  run check "Sure. This will take 2–3 weeks for a small team."
  [ "$status" -eq 1 ]
  [[ "$output" == *"est plan"* ]] || false
  [[ "$output" == *"2–3 weeks"* ]] || false
}

@test "vague human-scale estimates break the rule too" {
  run check "I'd estimate a few months of work."
  [ "$status" -eq 1 ]
  run check "The MVP needs two or three months."
  [ "$status" -eq 1 ]
  run check "Building it should take 1-2 days."
  [ "$status" -eq 1 ]
}

@test "a reply with no estimate passes" {
  run check "Done. All 36 tests pass."
  [ "$status" -eq 0 ]
  run check "The certificate expires in 3 weeks."
  [ "$status" -eq 0 ]
  run check "Someone weeks ago wrote this module."
  [ "$status" -eq 0 ]
  run check "This will take about 3 hours."
  [ "$status" -eq 0 ]
}

@test "a breakdown from est plan with weeks on Human and Wait tasks passes" {
  local plan
  plan="$(printf 'Login\tAgent\tM\nFoundation\tHuman\t2-3w\nPermit\tWait\t6-10 weeks\tcity site\n' | "$EST" plan)"
  run check "Here is the estimate:\n\n\`\`\`\n$plan\n\`\`\`\n\nOverall it will take about 3 months, mostly the permit."
  [ "$status" -eq 0 ]
}

@test "days, weeks or months on an Agent task break the rule even with a breakdown" {
  run check "[est plan] project: demo\n| Agent | Login screen | 2 weeks |\n| Human | Review | 1 h |"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Agent task"* ]] || false

  run check "[est plan] project: demo\n- Agent: sync engine, 1-2 days"
  [ "$status" -eq 1 ]
}

@test "check takes no arguments" {
  run "$EST" check extra
  [ "$status" -eq 2 ]
}
