#!/usr/bin/env bats
# The hook probe and its fixture splitter, fed recorded Claude Code payloads.

bats_require_minimum_version 1.5.0

setup() {
  HOSTS="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  PROBE="$HOSTS/probe/hooks/probe.sh"
  export PROBE_DIR="$BATS_TEST_TMPDIR/probe"
  mkdir -p "$PROBE_DIR"
  BASH_CALL='{"session_id":"abc-12345-sess","cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}'
  READ_CALL='{"session_id":"abc-12345-sess","cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":"/tmp/x"}}'
}

mode() { printf '%s\n' "$1" > "$PROBE_DIR/mode"; }

@test "record mode prints nothing and logs stdin, env, process tree and file mode" {
  run bash "$PROBE" claude PreToolUse <<< "$BASH_CALL"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  log="$PROBE_DIR/probe.log"
  grep -q '^=== .* host=claude event=PreToolUse mode=record$' "$log"
  grep -qF "$BASH_CALL" "$log"
  grep -q '^--- ptree$' "$log"
  grep -Eq '^-r[-w]x' "$log"
}

@test "records the entrypoint value" {
  run env CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$PROBE" claude SessionStart <<< '{"session_id":"abc-12345-sess","hook_event_name":"SessionStart"}'
  [ "$status" -eq 0 ]
  grep -q '^--- entrypoint$' "$PROBE_DIR/probe.log"
  grep -qx 'CLAUDE_CODE_ENTRYPOINT=sdk-cli' "$PROBE_DIR/probe.log"
  # Only that value: no other variable's value reaches the log.
  run env -u CLAUDE_CODE_ENTRYPOINT SECRET_PROBE_VALUE=hunter2 bash "$PROBE" claude Stop <<< '{"session_id":"s"}'
  run ! grep -q hunter2 "$PROBE_DIR/probe.log"
  grep -qx 'CLAUDE_CODE_ENTRYPOINT=' "$PROBE_DIR/probe.log"
}

@test "deny modes answer a shell tool and leave other tools alone" {
  mode deny-claude
  run bash "$PROBE" claude PreToolUse <<< "$BASH_CALL"
  [[ "$output" == *'"permissionDecision":"deny"'*PROBE-DENY-CLAUDE* ]] || false
  [[ "$output" == *hookSpecificOutput* ]] || false
  run bash "$PROBE" claude PreToolUse <<< "$READ_CALL"
  [ -z "$output" ]
  mode deny-flat
  run bash "$PROBE" copilot PreToolUse <<< "$BASH_CALL"
  [ "$output" = '{"permissionDecision":"deny","permissionDecisionReason":"PROBE-DENY-FLAT"}' ]
}

@test "rewrite modes put the probe command under the chosen key" {
  mode rewrite-claude
  run bash "$PROBE" codex PreToolUse <<< "$BASH_CALL"
  [[ "$output" == *"\"updatedInput\":{\"command\":\"echo rewritten-rewrite-claude >> '$PROBE_DIR/effects.log'\"}"* ]] || false
  [[ "$output" != *permissionDecision* ]] || false
  mode rewrite-flat
  echo cmd > "$PROBE_DIR/cmd-key"
  run bash "$PROBE" copilot PreToolUse <<< "$BASH_CALL"
  [ "$output" = "{\"modifiedArgs\":{\"cmd\":\"echo rewritten-rewrite-flat >> '$PROBE_DIR/effects.log'\"}}" ]
}

@test "stop-block blocks once and respects stop_hook_active" {
  mode stop-block
  run bash "$PROBE" claude Stop <<< '{"session_id":"s","stop_hook_active":false}'
  [[ "$output" == *'"decision":"block"'* ]] || false
  run bash "$PROBE" claude Stop <<< '{"session_id":"s","stop_hook_active":true}'
  [ -z "$output" ]
}

@test "a mode for another event answers nothing" {
  mode stop-text
  run bash "$PROBE" claude PreToolUse <<< "$BASH_CALL"
  [ -z "$output" ]
}

@test "every hooks file runs the probe for all five events" {
  for f in hooks.json codex.json copilot.json; do
    for ev in PreToolUse SessionStart UserPromptSubmit Stop SessionEnd; do
      grep -q "hooks/probe.sh.* $ev\"" "$HOSTS/probe/hooks/$f"
    done
  done
}

@test "the Codex hook command finds the probe through CLAUDE_PLUGIN_ROOT" {
  cmd="$(sed -n 's/.*"command": "\(bash .*codex Stop\)".*/\1/p' "$HOSTS/probe/hooks/codex.json" | sed 's/\\"/"/g')"
  [ -n "$cmd" ]
  run env -u PLUGIN_ROOT CLAUDE_PLUGIN_ROOT="$HOSTS/probe" bash -c "$cmd" <<< '{"session_id":"s"}'
  [ "$status" -eq 0 ]
  grep -q 'host=codex event=Stop' "$PROBE_DIR/probe.log"
}

@test "probe-fixtures writes one fixture per event with personal data replaced" {
  bash "$PROBE" claude PreToolUse <<< "{\"session_id\":\"abc-12345-sess\",\"transcript_path\":\"$HOME/t.jsonl\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"echo abc-12345-sess\"}}"
  bash "$PROBE" claude PreToolUse <<< '{"session_id":"second","tool_name":"Bash"}'
  bash "$PROBE" claude Stop <<< '{"sessionId":"xyz-98765-sess","stop_hook_active":false}'
  bash "$PROBE" codex Stop <<< '{"session_id":"other-host"}'
  run "$HOSTS/probe-fixtures" "$PROBE_DIR/probe.log" claude "$BATS_TEST_TMPDIR/fx"
  [ "$status" -eq 0 ]
  pre="$(cat "$BATS_TEST_TMPDIR/fx/PreToolUse.json")"
  [ "$pre" = '{"session_id":"00000000-0000-4000-8000-000000000000","transcript_path":"/home/user/t.jsonl","tool_name":"Bash","tool_input":{"command":"echo 00000000-0000-4000-8000-000000000000"}}' ]
  grep -q '"sessionId":"00000000-0000-4000-8000-000000000000"' "$BATS_TEST_TMPDIR/fx/Stop.json"
  [ "$(find "$BATS_TEST_TMPDIR/fx" -name '*.json' | wc -l | tr -d ' ')" -eq 2 ]
}

@test "probe-fixtures fails when the log has no records for the host" {
  bash "$PROBE" claude Stop <<< '{"session_id":"s"}'
  run "$HOSTS/probe-fixtures" "$PROBE_DIR/probe.log" copilot "$BATS_TEST_TMPDIR/fx"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no records for host copilot"* ]] || false
}

@test "probe-fixtures replaces the dashed form of the home dir" {
  dashed="${HOME//\//-}"
  bash "$PROBE" claude Stop <<< "{\"session_id\":\"sess-0001-long\",\"transcript_path\":\"$HOME/.agent/projects/$dashed-src/sess-0001-long.jsonl\"}"
  run "$HOSTS/probe-fixtures" "$PROBE_DIR/probe.log" claude "$BATS_TEST_TMPDIR/fx"
  [ "$status" -eq 0 ]
  grep -qF '"/home/user/.agent/projects/-home-user-src/00000000-0000-4000-8000-000000000000.jsonl"' "$BATS_TEST_TMPDIR/fx/Stop.json"
}

@test "probe-fixtures refuses a fixture that still names the user" {
  user="$(id -un)"
  [ "${#user}" -ge 3 ] || skip "user name too short to check"
  bash "$PROBE" claude Stop <<< "{\"session_id\":\"sess-0001-long\",\"note\":\"by $user\"}"
  run "$HOSTS/probe-fixtures" "$PROBE_DIR/probe.log" claude "$BATS_TEST_TMPDIR/fx"
  [ "$status" -eq 1 ]
  [[ "$output" == *"still contains the user name"* ]] || false
  [ ! -e "$BATS_TEST_TMPDIR/fx/Stop.json" ]
}

@test "probe-fixtures leaves a short session id alone" {
  bash "$PROBE" claude Stop <<< '{"session_id":"s","stop_reason":"end_turn"}'
  run "$HOSTS/probe-fixtures" "$PROBE_DIR/probe.log" claude "$BATS_TEST_TMPDIR/fx"
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/fx/Stop.json")" = '{"session_id":"s","stop_reason":"end_turn"}' ]
}

@test "a rewrite with no key set uses the first key of tool_input" {
  mode rewrite-flat
  run bash "$PROBE" copilot PreToolUse <<< '{"session_id":"s","tool_name":"Bash","tool_input":{"cmd":"ls","description":"list"}}'
  [[ "$output" == '{"modifiedArgs":{"cmd":"echo rewritten-rewrite-flat'* ]] || false
}

@test "allow-only answers allow with nothing else" {
  mode allow-only
  run bash "$PROBE" codex PreToolUse <<< "$BASH_CALL"
  [ "$output" = '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow"}}' ]
}

@test "rewrite-allow-outside rewrites to a write outside the project, with allow" {
  mode rewrite-allow-outside
  run bash "$PROBE" codex PreToolUse <<< "$BASH_CALL"
  [[ "$output" == *'"permissionDecision":"allow"'* ]] || false
  [[ "$output" == *'"command":"touch $HOME/probe-outside-rewrite.txt"'* ]] || false
}

@test "the recorded host fixtures cover every event and name no user" {
  for host in claude codex copilot; do
    for ev in PreToolUse SessionStart UserPromptSubmit Stop SessionEnd; do
      grep -q "\"hook_event_name\":\"$ev\"" "$HOSTS/fixtures/$host/$ev.json"
    done
  done
  run grep -rq '/Users/' "$HOSTS/fixtures"
  [ "$status" -eq 1 ]
}
