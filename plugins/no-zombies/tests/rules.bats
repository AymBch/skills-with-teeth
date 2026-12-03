#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  unset NZ_ALLOW
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
  mkdir -p "$XDG_CONFIG_HOME/no-zombies"
}

# deny <rule> <cmd...>: nz check denies with exit 2 naming the rule.
deny() {
  local rule="$1"; shift
  run "$NZ" check -- "$@"
  [ "$status" -eq 2 ]
  [[ "${lines[0]}" == "no-zombies: denied by rule $rule: "* ]]
  [[ "${lines[1]}" == "Fix: "* ]]
  [[ "${lines[2]}" == "Allow (user only): export NZ_ALLOW=$rule or add the line \"allow $rule\" to ~/.config/no-zombies/config" ]]
}

# allow <cmd...>: nz check allows silently.
allow() {
  run "$NZ" check -- "$@"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "self-match-wait: plain pgrep -f pattern is denied" {
  deny self-match-wait pgrep -f server
}

@test "self-match-wait: pkill -f in a chain is denied" {
  deny self-match-wait "npm start & sleep 1; pkill -f 'node server.js'"
}

@test "self-match-wait: combined flags are denied" {
  deny self-match-wait pgrep -fl myapp
}

@test "self-match-wait: bracket trick passes" {
  allow pgrep -f '[s]erver'
}

@test "self-match-wait: pgrep without -f passes" {
  allow pgrep server
}

@test "self-match-wait: pattern from a variable passes" {
  allow 'pkill -f "$PATTERN"'
}

@test "long-sleep: sleep 3600 is denied" {
  deny long-sleep sleep 3600
}

@test "long-sleep: suffixes m h d are converted" {
  deny long-sleep sleep 11m
  deny long-sleep sleep 1h
  deny long-sleep sleep 1d
}

@test "long-sleep: several arguments add up" {
  deny long-sleep sleep 5m 6m
}

@test "long-sleep: infinity is denied" {
  deny long-sleep sleep infinity
}

@test "long-sleep: 600 s, 10m and short sleeps pass" {
  allow sleep 600
  allow sleep 10m
  allow sleep 0.5
  allow 'sleep 2; echo done'
}

@test "long-sleep: a sleep under timeout passes" {
  allow timeout 700 sleep 700
  deny long-sleep 'timeout 5 true; sleep 700'
}

@test "newline separates commands" {
  deny long-sleep $'sleep 700\necho done'
  allow $'sleep 500\nsleep 500'
  deny self-match-wait $'echo hi\npgrep -f server'
}

@test "unbounded-wait: until or while inside prose is not a loop" {
  allow 'echo "wait until ready"'
  allow 'git commit -m "fix while loop"'
}

@test "unbounded-wait: loop after a separator or newline is denied" {
  deny unbounded-wait 'echo go; while true; do sleep 1; done'
  deny unbounded-wait 'make && until curl -s localhost; do sleep 1; done'
  deny unbounded-wait $'echo go\nwhile true; do sleep 1; done'
}

@test "unbounded-wait: until polling is denied" {
  deny unbounded-wait 'until curl -s localhost:8080; do sleep 1; done'
}

@test "unbounded-wait: while true is denied" {
  deny unbounded-wait 'while true; do sleep 1; done'
}

@test "unbounded-wait: counter loop passes" {
  allow 'i=0; while [ $i -lt 30 ]; do i=$((i+1)); sleep 1; done'
}

@test "unbounded-wait: for over seq passes" {
  allow 'for i in $(seq 1 30); do curl -s localhost && break; sleep 1; done'
}

@test "unbounded-wait: timeout wrapper passes" {
  allow "timeout 60 bash -c 'until curl -s localhost; do sleep 1; done'"
}

@test "unbounded-wait: while read loop is not a wait" {
  allow 'while read -r line; do echo "$line"; done < file'
}

@test "NZ_ALLOW allows the named rule only" {
  NZ_ALLOW=long-sleep allow sleep 3600
  NZ_ALLOW="unbounded-wait,long-sleep" allow sleep 3600
  NZ_ALLOW=long-sleep deny unbounded-wait 'while true; do sleep 1; done'
}

@test "user config file allows a rule" {
  printf '# note\nallow long-sleep\n' > "$XDG_CONFIG_HOME/no-zombies/config"
  allow sleep 3600
  deny self-match-wait pgrep -f server
}

@test "a config file inside the project is ignored" {
  local proj="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$proj/.config/no-zombies" "$proj/no-zombies"
  printf 'allow long-sleep\n' > "$proj/.config/no-zombies/config"
  printf 'allow long-sleep\n' > "$proj/no-zombies/config"
  printf 'allow long-sleep\n' > "$proj/.no-zombies"
  cd "$proj"
  deny long-sleep sleep 3600
}

@test "check without a command is allowed" {
  allow
}
