#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

SKILL="$BATS_TEST_DIRNAME/../skills/no-homework/SKILL.md"

@test "SKILL.md has a name and a description under 200 bytes" {
  grep -qx 'name: no-homework' "$SKILL"
  local description
  description="$(sed -n 's/^description: //p' "$SKILL")"
  [ -n "$description" ]
  [ "$(printf '%s' "$description" | wc -c | tr -d ' ')" -le 200 ]
}

@test "names the commands and the four reasons" {
  local item
  for item in 'hw check' 'hw report' 'hw doctor' '[you · <reason>]' \
    needs-approval needs-credentials no-access your-choice; do
    grep -qF -- "$item" "$SKILL" || { echo "missing: $item"; false; }
  done
}

@test "every hw command the skill names is in hw usage" {
  run --separate-stderr "$HW"
  local usage="$stderr" cmd
  for cmd in $(grep -o 'hw [a-z][a-z]*' "$SKILL" | awk '{ print $2 }' | sort -u); do
    grep -q "hw $cmd" <<< "$usage" || { echo "not in usage: hw $cmd"; false; }
  done
}

@test "never tells the agent to edit the always-mine file" {
  ! grep -qi 'always-mine' "$SKILL"
}
