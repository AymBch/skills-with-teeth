#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

SKILL="$BATS_TEST_DIRNAME/../skills/honest-estimates/SKILL.md"

@test "SKILL.md has a name and a description under 200 bytes" {
  grep -qx 'name: honest-estimates' "$SKILL"
  local description
  description="$(sed -n 's/^description: //p' "$SKILL")"
  [ -n "$description" ]
  [ "$(printf '%s' "$description" | wc -c | tr -d ' ')" -le 200 ]
}

@test "every est command the skill names is in est usage" {
  run --separate-stderr "$EST"
  local usage="$stderr" cmd
  for cmd in $(grep -o 'est [a-z][a-z]*' "$SKILL" | awk '{ print $2 }' | sort -u); do
    grep -q "est $cmd" <<< "$usage" || { echo "not in usage: est $cmd"; false; }
  done
}
