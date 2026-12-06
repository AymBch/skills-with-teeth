#!/usr/bin/env bats

# no-zombies on Codex: hooks/codex.json runs the same adapters with the host
# "codex". Payloads are the ones Codex CLI 0.174.0 sent to the hook probe
# (tests/hosts/fixtures/codex, docs/hosts/codex.md). Codex applies a rewrite
# only with "allow", which skips the user's approval prompt, so on Codex the
# adapter denies and never rewrites; each hook's parent is Codex's shared
# app-server daemon.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  LDIR="$XDG_STATE_HOME/no-zombies"
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/codex" && pwd)"
  SID="00000000-0000-4000-8000-000000000000"
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle in these tests"
}

teardown() {
  kill_tracked
}

# The command codex.json runs for an event, as Codex's shell would see it.
codex_command() {
  sed -n "/\"$1\"/,/\"command\":/s/.*\"command\": \"\\(.*\\)\",*$/\\1/p" "$PLUGIN/hooks/codex.json" | head -n 1 | sed 's/\\"/"/g'
}

# codex_hook <event> [json]: run codex.json's command for an event on the
# recorded payload (or the given JSON), with the plugin root Codex sets.
codex_hook() {
  local json="${2:-$(cat "$FIXTURES/$1.json")}"
  printf '%s\n' "$json" | env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$(codex_command "$1")"
}

# The recorded PreToolUse payload with another command.
pre_json() {
  python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
d["tool_input"]["command"] = sys.argv[2]
print(json.dumps(d))' "$FIXTURES/PreToolUse.json" "$1"
}

# Decode hookSpecificOutput.<key> with an independent decoder.
answer() {
  printf '%s' "$1" | python3 -I -c '
import json, sys
sys.stdout.write(json.load(sys.stdin)["hookSpecificOutput"].get(sys.argv[1], ""))' "$2"
}

# Start a tracked process in its own process group, outside nz.
start_group_proc() {
  local pid
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  printf '%s\n' "$pid"
}

wait_gone() {
  local i=0
  while kill -0 "$1" 2>/dev/null && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  ! kill -0 "$1" 2>/dev/null
}

@test "codex.json runs the four adapters through bash with the host codex" {
  python3 -m json.tool "$PLUGIN/hooks/codex.json" >/dev/null
  [ "$(codex_command PreToolUse)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/pre-tool-use.sh" codex' ]
  [ "$(codex_command SessionStart)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh" codex' ]
  [ "$(codex_command Stop)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/stop.sh" codex' ]
  [ "$(codex_command SessionEnd)" = 'bash "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/hooks/session-end.sh" codex' ]
  grep -A1 'session-end.sh' "$PLUGIN/hooks/codex.json" | grep -q '"timeout": 3'
}

@test "a Codex command that breaks no rule gets no answer: no rewrite, no allow" {
  run codex_hook PreToolUse
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$LDIR/wrap-failures.log" ]
}

@test "each prevention rule is denied on Codex in the Claude shape, with nz check's Fix line" {
  local cmd
  for cmd in 'while pgrep -f myserver; do sleep 1; done' 'sleep 900' 'until curl -s localhost:1; do sleep 1; done'; do
    run codex_hook PreToolUse "$(pre_json "$cmd")"
    [ "$status" -eq 0 ]
    [ "$(answer "$output" permissionDecision)" = deny ]
    [ "$(answer "$output" hookEventName)" = PreToolUse ]
    [[ "$(answer "$output" permissionDecisionReason)" == *"Fix:"* ]] || false
    # NZ_ALLOW from the user's shell doesn't reach Codex hooks: not offered.
    [[ "$(answer "$output" permissionDecisionReason)" == *'add the line "allow '* ]] || false
    [[ "$output" != *NZ_ALLOW* ]] || false
    [[ "$output" != *updatedInput* ]] || false
    [[ "$output" != *'"allow"'* ]] || false
  done
}

@test "SessionStart records the hook's parent, Codex's daemon, as owner" {
  cp "$FIXTURES/SessionStart.json" "$BATS_TEST_TMPDIR/start.json"
  CLAUDE_PLUGIN_ROOT="$PLUGIN" sh -c 'echo $$ > "$1/owner"; bash -c "$2" < "$1/start.json"; true' sh "$BATS_TEST_TMPDIR" "$(codex_command SessionStart)"
  [ "$(cut -f1 "$LDIR/$SID.session")" = "$(cat "$BATS_TEST_TMPDIR/owner")" ]
}

@test "SessionEnd returns within Codex's 3 s and still cleans the session" {
  local mine decoy
  mine="$(start_group_proc)"
  decoy="$(start_decoy)"
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$PLUGIN/bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$PLUGIN/bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$PLUGIN/bin/lib/proc.sh"
  NZ_SESSION="$SID" nz_ledger_append process "$mine" "$(nz_proc_start_time "$mine")" "$mine" "sleep 600" "$(date +%s)" Owned
  SECONDS=0
  run codex_hook SessionEnd
  [ "$status" -eq 0 ]
  [ "$SECONDS" -lt 3 ]
  wait_gone "$mine"
  kill -0 "$decoy"
}

@test "Codex calling a hook twice does no harm" {
  local mine
  mine="$(start_group_proc)"
  codex_hook SessionStart
  codex_hook SessionStart
  codex_hook PreToolUse
  codex_hook PreToolUse
  codex_hook Stop
  codex_hook Stop
  codex_hook SessionEnd
  codex_hook SessionEnd
  sleep 0.5
  kill -0 "$mine"
  [ -f "$LDIR/$SID.session" ]
}

@test "each adapter fails open on input that is not JSON, and logs it" {
  local event
  for event in PreToolUse SessionStart Stop SessionEnd; do
    run codex_hook "$event" 'not json at all'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
  [ "$(grep -c 'not JSON' "$LDIR/wrap-failures.log")" -eq 3 ]
}

@test "nz doctor names Codex and what it needs" {
  run "$NZ" doctor
  [[ "$output" == *"hooks: on Codex, trust them first in /hooks"* ]] || false
  codex_hook SessionStart
  run "$NZ" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"hooks: codex, last ran "*" s ago"* ]] || false
  [[ "$output" == *"each plugin update turns the hooks off until you trust them again in /hooks"* ]] || false
  [[ "$output" == *"commands are checked but not recorded"* ]] || false
  [[ "$output" == *"allow a rule in ~/.config/no-zombies/config"* ]] || false
}
