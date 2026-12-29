#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

HOOK="$(cd "$BATS_TEST_DIRNAME/../hooks" && pwd)/pre-tool-use.sh"

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  LDIR="$XDG_STATE_HOME/no-zombies"
  command -v python3 >/dev/null || skip "python3 needed as the JSON oracle in these tests"
}

teardown() {
  kill_tracked
}

# JSON-encode a string with an independent encoder (python), for hook input.
jenc() {
  python3 -I -c 'import json,sys; sys.stdout.write(json.dumps(sys.argv[1]))' "$1"
}

# Build the PreToolUse hook JSON for a session id and a command.
hook_input() {
  printf '{"session_id":%s,"transcript_path":"/x/t.jsonl","cwd":"/x","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":%s,"description":"d"}}' \
    "$(jenc "$1")" "$(jenc "$2")"
}

# Decode a JSON output field with the independent decoder:
#   json_get <json-text> <hookSpecificOutput key | updatedInput.command>
json_get() {
  printf '%s' "$1" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)["hookSpecificOutput"]
k = sys.argv[1]
sys.stdout.write(d["updatedInput"]["command"] if k == "command" else d[k])
' "$2"
}

# The exact rewrite the hook must produce for a session id and a command.
wrapped_of() {
  printf 'if [ -x %s ]; then NZ_FAIL_OPEN=1 NZ_SESSION=%s %s run -- bash -c %s; else bash -c %s; fi' \
    "'$NZ'" "$1" "'$NZ'" "'$2'" "'$2'"
}

# Run the hook on raw stdin text.
run_hook() {
  run --separate-stderr "$HOOK" <<< "$1"
}

# Assert the rewritten command round-trips: running it gives the same output
# and exit code as running the original under bash -c.
assert_round_trip() {
  local cmd="$1" want want_rc got got_rc wrapped
  want="$(bash -c "$cmd" 2>&1; echo "rc=$?")"
  run_hook "$(hook_input rt-session "$cmd")"
  [ "$status" -eq 0 ]
  wrapped="$(json_get "$output" command)"
  got="$(bash -c "$wrapped" 2>&1; echo "rc=$?")"
  [ "$got" = "$want" ]
}

@test "rewrites a Bash command to run through nz run with the session id, visibly" {
  run_hook "$(hook_input abc-123 'echo hi')"
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" hookEventName)" = "PreToolUse" ]
  local cmd
  cmd="$(json_get "$output" command)"
  [ "$cmd" = "$(wrapped_of abc-123 'echo hi')" ]
}

@test "never decides permissions: no permissionDecision in the answer, only updatedInput" {
  run_hook "$(hook_input abc-123 'echo hi')"
  [ "$status" -eq 0 ]
  [[ "$output" != *permissionDecision* ]]
  [[ "$output" == *updatedInput* ]]
}

@test "every other tool_input field survives unchanged in updatedInput" {
  run_hook '{"session_id":"s9","tool_name":"Bash","tool_input":{"command":"echo hi","timeout":5000,"run_in_background":true,"description":"say \"hi\"\n","ratio":-1.5e3,"none":null,"off":false,"nested":{"command":"no"},"list":[1]}}'
  [ "$status" -eq 0 ]
  printf '%s' "$output" | python3 -I -c '
import json, sys
u = json.load(sys.stdin)["hookSpecificOutput"]["updatedInput"]
assert u["timeout"] == 5000 and type(u["timeout"]) is int, u
assert u["run_in_background"] is True, u
assert u["description"] == "say \"hi\"\n", u
assert u["ratio"] == -1500.0, u
assert u["none"] is None and u["off"] is False, u
assert "echo hi" in u["command"], u
'
}

@test "fail open: a refused Ledger (dir others can write) still runs the command, unrecorded" {
  mkdir -p "$LDIR"
  chmod 0777 "$LDIR"
  run_hook "$(hook_input fo-session 'echo ran-anyway; exit 3')"
  local cmd
  cmd="$(json_get "$output" command)"
  run --separate-stderr bash -c "$cmd"
  chmod 0700 "$LDIR"
  [ "$status" -eq 3 ]
  [ "$output" = "ran-anyway" ]
  [ ! -e "$LDIR/fo-session.tsv" ]
}

@test "fail open: a refused Ledger file is logged in wrap-failures.log when the dir is safe" {
  mkdir -p "$LDIR"
  chmod 0700 "$LDIR"
  : > "$LDIR/fo2.tsv"
  chmod 0666 "$LDIR/fo2.tsv"
  run_hook "$(hook_input fo2 'echo ran-anyway')"
  local cmd
  cmd="$(json_get "$output" command)"
  run --separate-stderr bash -c "$cmd"
  [ "$status" -eq 0 ]
  [ "$output" = "ran-anyway" ]
  grep -q "nz run" "$LDIR/wrap-failures.log"
}

@test "fail open: with nz missing the wrapper runs the original command" {
  local tmp="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$tmp/hooks"
  cp "$HOOK" "$tmp/hooks/pre-tool-use.sh"
  run --separate-stderr "$tmp/hooks/pre-tool-use.sh" <<< "$(hook_input nz-gone 'echo still-runs; exit 4')"
  [ "$status" -eq 0 ]
  local cmd
  cmd="$(json_get "$output" command)"
  run --separate-stderr bash -c "$cmd"
  [ "$status" -eq 4 ]
  [ "$output" = "still-runs" ]
}

@test "the rewritten command runs the original and records it in the session Ledger" {
  run_hook "$(hook_input rec-session 'echo recorded-ok')"
  local cmd
  cmd="$(json_get "$output" command)"
  run bash -c "$cmd"
  [ "$status" -eq 0 ]
  [ "$output" = "recorded-ok" ]
  grep -q "echo recorded-ok" "$LDIR/rec-session.tsv"
}

@test "round trip: single quotes" {
  assert_round_trip "printf '%s\\n' \"it's\" 'a'\\''b'"
}

@test "round trip: double quotes, backslashes and dollar signs" {
  assert_round_trip 'echo "a\\b \"q\" $HOME \$HOME `echo bt`" "$((1+2))"'
}

@test "round trip: newlines, tabs and a multi-line script" {
  assert_round_trip $'x=1\nif [ "$x" = 1 ]; then\n\techo "one\\ntwo"\nfi\necho done'
}

@test "round trip: a here-document" {
  assert_round_trip $'cat <<\'EOF\'\nline $one \\two\nEOF'
}

@test "round trip: non-ASCII text, escaped or raw in the input" {
  assert_round_trip 'echo "héllo ✓ 日本 😀"'
  # The same command with every non-ASCII char sent as a \u escape.
  run_hook '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"echo \u00e9\u2713 \ud83d\ude00"}}'
  [ "$status" -eq 0 ]
  local cmd
  cmd="$(json_get "$output" command)"
  [[ "$cmd" == *"run -- bash -c 'echo é✓ 😀'; else"* ]]
}

@test "round trip: exit code and stderr pass through" {
  assert_round_trip 'echo out; echo err >&2; exit 7'
}

@test "round trip: a command with a trailing newline and a leading dash" {
  assert_round_trip $'echo kept\n'
  assert_round_trip '-n 2>/dev/null; echo x'
}

@test "input with extra fields, nesting and any key order still works" {
  run_hook '{"tool_input":{"timeout":5,"nested":{"command":"no"},"command":"echo yes","list":[1,{"a":"b"},[]]},"tool_name":"Bash","flag":true,"none":null,"n":-1.5e3,"session_id":"s2"}'
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" command)" = "$(wrapped_of s2 'echo yes')" ]
}

@test "a tool other than Bash passes through: no output, nothing logged" {
  run_hook '{"session_id":"s3","tool_name":"Read","tool_input":{"file_path":"/x"}}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$LDIR/wrap-failures.log" ]
}

@test "broken input passes through: no output, exit 0, failure logged" {
  local bad
  for bad in \
    'not json at all' \
    '' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"echo hi"' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"bad \q escape"}}' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"lone \ud83d surrogate"}}' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"nul \u0000"}}' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"echo hi"}} trailing' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{}}' \
    '{"tool_name":"Bash","tool_input":{"command":"echo hi"}}' \
    '{"session_id":"s4","tool_input":{"command":"echo hi"}}' \
    '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":123}}' \
    '{"session_id":"../evil","tool_name":"Bash","tool_input":{"command":"echo hi"}}' \
    '{"session_id":"","tool_name":"Bash","tool_input":{"command":"echo hi"}}' \
    '{"session_id":"a b","tool_name":"Bash","tool_input":{"command":"echo hi"}}'; do
    rm -f "$LDIR/wrap-failures.log"
    run_hook "$bad"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    [ -s "$LDIR/wrap-failures.log" ]
  done
}

@test "the failure log is private and one line per failure" {
  run_hook 'garbage'
  run_hook 'more garbage'
  [ "$(wc -l < "$LDIR/wrap-failures.log" | tr -d ' ')" = "2" ]
  case "$(uname)" in
    Darwin) [ "$(stat -f %Lp "$LDIR/wrap-failures.log")" = "600" ] ;;
    *) [ "$(stat -c %a "$LDIR/wrap-failures.log")" = "600" ] ;;
  esac
}

@test "a Ledger dir that others can write is not used for the failure log; still fails open" {
  mkdir -p "$LDIR"
  chmod 0777 "$LDIR"
  run_hook 'garbage'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$LDIR/wrap-failures.log" ]
  chmod 0700 "$LDIR"
}

# Prevention rules (nz check) run before wrapping.

# Assert the hook denied: deny JSON, exit 0, reason names the rule and the override.
assert_denied() {
  local rule="$1" reason
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" permissionDecision)" = "deny" ]
  [ "$(json_get "$output" hookEventName)" = "PreToolUse" ]
  [[ "$output" != *updatedInput* ]]
  reason="$(json_get "$output" permissionDecisionReason)"
  [[ "$reason" == *"rule $rule"* ]]
  [[ "$reason" == *"NZ_ALLOW=$rule"* ]]
}

@test "denies a self-matching pgrep -f wait and says how to allow it" {
  run_hook "$(hook_input d1 'while pgrep -f myserver; do sleep 1; done')"
  assert_denied self-match-wait
}

@test "denies a sleep over 600 seconds and says how to allow it" {
  run_hook "$(hook_input d2 'sleep 900')"
  assert_denied long-sleep
}

@test "denies an unbounded wait loop and says how to allow it" {
  run_hook "$(hook_input d3 'until curl -s localhost:1; do sleep 1; done')"
  assert_denied unbounded-wait
}

@test "safe forms are still wrapped" {
  local c
  for c in 'pgrep -f "[m]yserver"''sleep 5' 'for i in 1 2 3; do echo $i; done'; do
    run_hook "$(hook_input ok1 "$c")"
    [ "$status" -eq 0 ]
    [ "$(json_get "$output" command)" = "$(wrapped_of ok1 "$c")" ]
  done
}

@test "NZ_ALLOW from the hook's environment allows the rule: command is wrapped" {
  NZ_ALLOW=long-sleep run_hook "$(hook_input a1 'sleep 900')"
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" command)" = "$(wrapped_of a1 'sleep 900')" ]
}

@test "NZ_ALLOW for one rule does not allow another" {
  NZ_ALLOW=long-sleep run_hook "$(hook_input a2 'until false; do sleep 1; done')"
  assert_denied unbounded-wait
}

@test "the user config file allows a rule, under XDG_CONFIG_HOME" {
  mkdir -p "$BATS_TEST_TMPDIR/xdg/no-zombies"
  printf 'allow long-sleep\n' > "$BATS_TEST_TMPDIR/xdg/no-zombies/config"
  XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg" run_hook "$(hook_input a3 'sleep 900')"
  [ "$(json_get "$output" command)" = "$(wrapped_of a3 'sleep 900')" ]
}

@test "the user config file allows a rule, under HOME/.config" {
  mkdir -p "$BATS_TEST_TMPDIR/home/.config/no-zombies"
  printf 'allow long-sleep\n' > "$BATS_TEST_TMPDIR/home/.config/no-zombies/config"
  unset XDG_CONFIG_HOME
  HOME="$BATS_TEST_TMPDIR/home" run_hook "$(hook_input a4 'sleep 900')"
  [ "$(json_get "$output" command)" = "$(wrapped_of a4 'sleep 900')" ]
}

@test "a config file in the current directory cannot allow a rule" {
  local d="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$d/.no-zombies" "$d/.config/no-zombies" "$BATS_TEST_TMPDIR/emptyhome"
  printf 'allow long-sleep\n' > "$d/.no-zombies/config"
  printf 'allow long-sleep\n' > "$d/config"
  printf 'allow long-sleep\n' > "$d/.config/no-zombies/config"
  cd "$d"
  unset XDG_CONFIG_HOME NZ_ALLOW
  HOME="$BATS_TEST_TMPDIR/emptyhome" run_hook "$(hook_input a5 'sleep 900')"
  assert_denied long-sleep
}

# A sandbox can let a plain `gh` read run outside, and matches it by its first words: wrapped, it no
# longer matches. It starts nothing that outlives it, so there is nothing to record.
@test "a plain gh read is left as written" {
  local cmd
  for cmd in "gh run list" "gh run view 123 --log-failed" "gh pr list --state open" "gh pr view 7 --json title,body" \
    "gh repo view" "gh pr list --search 'is:open author:@me'" 'gh pr list --search "a b"'; do
    run_hook "$(hook_input s1 "$cmd")"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || { echo "rewritten: $cmd"; false; }
  done
  [ ! -s "$LDIR/wrap-failures.log" ]
}

@test "any other gh command, and a gh read with more to it, is still wrapped" {
  local cmd
  for cmd in "gh pr merge 7" "gh api user" "gh run watch 1" "gh pr viewx" "gh pr checkout 7" "gh run list; sleep 1" \
    "gh run list && ls" "gh run list | cat" "gh run list > out" "gh run list &" 'gh pr view $(cat n)' 'gh pr view `cat n`' \
    'gh pr view "$N"' $'gh run list\nsleep 1' $'gh run list\r\nsleep 1' " gh run list" "GH_TOKEN=x gh run list" "/x/gh run list" \
    "gh run list 'a" "gh pr view <(ls)"; do
    run_hook "$(hook_input s1 "$cmd")"
    [ "$status" -eq 0 ]
    [ "$(json_get "$output" hookEventName)" = PreToolUse ] || { echo "not wrapped: $cmd"; false; }
  done
}

@test "a gh read in the background is still wrapped" {
  run_hook '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"gh run list","run_in_background":true}}'
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" hookEventName)" = PreToolUse ]
}

# Quoted a second time for `bash -c`, a <name@host> in the message looks like a redirect to the host,
# which then asks for approval; a session with nobody at the keyboard could not commit.
@test "a plain git commit is left as written, whatever its quoted message says" {
  local cmd
  for cmd in "git commit" "git commit -a --amend --no-edit" "git commit -m fix" "git commit -m 'a > b; c && d | e'" \
    'git commit -m "Fix <T> & co" -m "Co-Authored-By: A Name <a@example.com>"' \
    $'git commit -q -m "Fix\n\n- one; two\n\nCo-Authored-By: A Name <a@example.com>"' \
    "git commit --author='A Name <a@example.com>' -m x" 'git commit -m"a <b>"' "git commit -m 'costs \$5, \`x\`, \$(y)'"; do
    run_hook "$(hook_input s1 "$cmd")"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || { echo "rewritten: $cmd"; false; }
  done
  [ ! -s "$LDIR/wrap-failures.log" ]
}

@test "a git commit with a redirect, a substitution or a second command is still wrapped" {
  local cmd
  for cmd in "git commit -m x > out" "git commit -m x >> out" "git commit -m x 2>&1" "git commit -F - < msg" \
    "git commit -m 'a <b>' > out" 'git commit -m "a <b>">out' "git commit -F <(ls)" $'git commit -F - <<EOF\nx <a@b>\nEOF' \
    'git commit -m "$(cat msg)"' 'git commit -m $(cat msg)' 'git commit -m "`cat msg`"' 'git commit -m `cat msg`' 'git commit -m "$MSG"' \
    'git commit -m "a \" ; ls ; \" b"' "git commit -m 'a <b>'; ls" "git commit -m x && ls" "git commit -m x || ls" "git commit -m x | cat" \
    "git commit -m x &" $'git commit -m x\nls' $'git commit -m "a <b>"\nls' "git commit -m 'a'b';ls" "git add . && git commit -m 'a <b>'" \
    "git -c core.editor=x commit" "git commit-tree x" "git push" "X=1 git commit -m x" "(git commit -m x)" "git commit -m 'a"; do
    run_hook "$(hook_input s1 "$cmd")"
    [ "$status" -eq 0 ]
    [ "$(json_get "$output" hookEventName)" = PreToolUse ] || { echo "not wrapped: $cmd"; false; }
  done
}

@test "a git commit in the background is still wrapped" {
  run_hook '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"git commit -m x","run_in_background":true}}'
  [ "$status" -eq 0 ]
  [ "$(json_get "$output" hookEventName)" = PreToolUse ]
}
