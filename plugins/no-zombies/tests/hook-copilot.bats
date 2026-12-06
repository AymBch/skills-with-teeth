#!/usr/bin/env bats

# no-zombies on Copilot CLI: hooks/copilot.json runs the same adapters with
# the host "copilot". Payloads are the ones Copilot CLI 1.0.121 sent to the
# hook probe (tests/hosts/fixtures/copilot, docs/hosts/copilot.md): it applies
# a rewrite with no permissionDecision and keeps its approval prompt, and each
# hook's parent is the copilot process.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  LDIR="$XDG_STATE_HOME/no-zombies"
  PLUGIN="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../../tests/hosts/fixtures/copilot" && pwd)"
  SID="00000000-0000-4000-8000-000000000000"
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle in these tests"
}

teardown() {
  kill_tracked
}

# The command copilot.json runs for an event, as Copilot's shell would see it.
copilot_command() {
  awk -v ev="\"$1\"" 'index($0, ev) { f = 1; next } f && /"bash":/ { print; exit }' "$PLUGIN/hooks/copilot.json" |
    sed 's/.*"bash": "\(.*\)", "timeoutSec".*/\1/; s/\\"/"/g'
}

# copilot_hook <event> [json]: run copilot.json's command for an event on the
# recorded payload (or the given JSON), from the plugin root as Copilot does.
copilot_hook() {
  local json="${2:-$(cat "$FIXTURES/$1.json")}"
  (cd "$PLUGIN" && printf '%s\n' "$json" | env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$(copilot_command "$1")")
}

# The recorded PreToolUse payload with another command.
pre_json() {
  python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
d["tool_input"]["command"] = sys.argv[2]
print(json.dumps(d))' "$FIXTURES/PreToolUse.json" "$1"
}

# Decode the answer with an independent decoder: hookSpecificOutput.<key>, or
# updatedInput.<key>.
answer() {
  printf '%s' "$1" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)["hookSpecificOutput"]
k = sys.argv[1]
sys.stdout.write(str(d["updatedInput"][k[6:]] if k.startswith("input.") else d.get(k, "")))' "$2"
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

@test "copilot.json runs the four adapters through bash with the host copilot" {
  python3 -m json.tool "$PLUGIN/hooks/copilot.json" >/dev/null
  local event script
  for event in PreToolUse SessionStart Stop SessionEnd; do
    case "$event" in
      PreToolUse) script=pre-tool-use ;;
      SessionStart) script=session-start ;;
      Stop) script=stop ;;
      SessionEnd) script=session-end ;;
    esac
    [ "$(copilot_command "$event")" = "bash \"\${PLUGIN_ROOT:-\$CLAUDE_PLUGIN_ROOT}/hooks/$script.sh\" copilot" ]
  done
}

@test "the recorded Copilot command is rewritten through nz run, with no permission decision" {
  run copilot_hook PreToolUse
  [ "$status" -eq 0 ]
  [[ "$(answer "$output" input.command)" == *"NZ_SESSION=$SID "*" run -- bash -c "* ]] || false
  [ "$(answer "$output" input.description)" = "Append original hook mode to effects log" ]
  [[ "$output" != *permissionDecision* ]] || false
  [[ "$output" != *'"allow"'* ]] || false
}

@test "each prevention rule is denied on Copilot with nz check's reason and Fix line" {
  local cmd rule
  for cmd in 'while pgrep -f myserver; do sleep 1; done' 'sleep 900' 'until curl -s localhost:1; do sleep 1; done'; do
    run copilot_hook PreToolUse "$(pre_json "$cmd")"
    [ "$status" -eq 0 ]
    [ "$(answer "$output" permissionDecision)" = deny ]
    [[ "$(answer "$output" permissionDecisionReason)" == *"Fix:"* ]] || false
    [[ "$output" != *'"allow"'* ]] || false
  done
}

@test "SessionStart records the hook's parent, the copilot process, as owner" {
  local owner
  cp "$FIXTURES/SessionStart.json" "$BATS_TEST_TMPDIR/start.json"
  (cd "$PLUGIN" && CLAUDE_PLUGIN_ROOT="$PLUGIN" sh -c 'echo $$ > "$1/owner"; bash -c "$2" < "$1/start.json"; true' sh "$BATS_TEST_TMPDIR" "$(copilot_command SessionStart)")
  owner="$(cat "$BATS_TEST_TMPDIR/owner")"
  [ -f "$LDIR/$SID.session" ]
  [ "$(cut -f1 "$LDIR/$SID.session")" = "$owner" ]
}

@test "SessionEnd cleans the session's processes after Copilot has stopped the hook" {
  local mine decoy
  mine="$(start_group_proc)"
  decoy="$(start_decoy)"
  NZ_SESSION="$SID" "$NZ" sweep >/dev/null 2>&1 || true
  # shellcheck source=plugins/no-zombies/bin/lib/common.sh
  source "$PLUGIN/bin/lib/common.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/ledger.sh
  source "$PLUGIN/bin/lib/ledger.sh"
  # shellcheck source=plugins/no-zombies/bin/lib/proc.sh
  source "$PLUGIN/bin/lib/proc.sh"
  NZ_SESSION="$SID" nz_ledger_append process "$mine" "$(nz_proc_start_time "$mine")" "$mine" "sleep 600" "$(date +%s)" Owned
  # Copilot stops the hook ~2 s after it starts; the hook must return at once.
  SECONDS=0
  run copilot_hook SessionEnd
  [ "$status" -eq 0 ]
  [ "$SECONDS" -lt 2 ]
  wait_gone "$mine"
  kill -0 "$decoy"
}

@test "Copilot calling a hook twice does no harm" {
  local mine
  mine="$(start_group_proc)"
  copilot_hook SessionStart
  copilot_hook SessionStart
  run copilot_hook PreToolUse
  [[ "$(answer "$output" input.command)" == *"NZ_SESSION=$SID "* ]] || false
  copilot_hook Stop
  copilot_hook Stop
  copilot_hook SessionEnd
  copilot_hook SessionEnd
  sleep 0.5
  kill -0 "$mine"
  [ -f "$LDIR/$SID.session" ]
}

@test "each adapter fails open on input that is not JSON, and logs it" {
  local event
  for event in PreToolUse SessionStart Stop SessionEnd; do
    run copilot_hook "$event" 'not json at all'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
  [ "$(grep -c 'not JSON' "$LDIR/wrap-failures.log")" -eq 3 ]
  grep -q 'invalid hook JSON' "$LDIR/wrap-failures.log"
}

@test "nz doctor names Copilot and says where its report is" {
  run "$NZ" doctor
  [[ "$output" == *"hooks: none seen yet"* ]] || false
  copilot_hook SessionStart
  run "$NZ" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"hooks: copilot, last ran "*" s ago"* ]] || false
  [[ "$output" == *"copilot: the end-of-turn report is not shown there; run nz report to see it"* ]] || false
}

@test "the Claude Code adapters, called with no host, are noted as claude" {
  printf '{"session_id":"s1","hook_event_name":"SessionStart"}\n' | "$PLUGIN/hooks/session-start.sh"
  run "$NZ" doctor
  [[ "$output" == *"hooks: claude, last ran"* ]] || false
  [[ "$output" != *"copilot"* ]] || false
}
