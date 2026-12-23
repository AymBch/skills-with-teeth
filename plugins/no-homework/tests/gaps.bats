#!/usr/bin/env bats

# The wider imperative forms (ADR 0022): what they block, and what stays quiet.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_state_dir
  TRANSCRIPT="$BATS_TEST_DIRNAME/fixtures/claude-transcript-neutral.jsonl"
}

teardown() {
  teardown_state_dir
}

last_field() {
  tail -n 1 "$XDG_STATE_HOME/no-homework/handoffs.tsv" | awk -F'\t' -v n="$1" '{ print $n }'
}

# full <status> <reply>: check the reply with a transcript and compare the logged status.
full() {
  local rc=0
  "$HW" check --host claude --transcript "$TRANSCRIPT" <<<"$2" >/dev/null || rc=$?
  expect "$1" "$2" "$rc"
}

# plain <status> <reply>: the same with no transcript.
plain() {
  local rc=0
  "$HW" check --host codex <<<"$2" >/dev/null || rc=$?
  expect "$1" "$2" "$rc"
}

expect() {
  local got want_rc=0
  got="$(last_field 3)"
  [ "$1" = "blocked" ] && want_rc=1
  if [ "$got" != "$1" ] || [ "$3" -ne "$want_rc" ]; then
    printf 'want %s, got %s (exit %s): %s\n' "$1" "$got" "$3" "$2"
    return 1
  fi
}

@test "row 1: Run the tests: then a fence blocks" {
  full blocked $'Run the tests:\n```\nnpm test\n```'
  [ "$(last_field 5)" = "shell-handoff" ]
}

@test "row 2: To verify, run a command blocks" {
  full blocked 'To verify, run `pytest -q`.'
  [ "$(last_field 5)" = "shell-handoff" ]
}

@test "row 3: Then execute a command yourself blocks" {
  full blocked 'Then execute `./deploy.sh` yourself.'
  [ "$(last_field 5)" = "shell-handoff" ]
}

@test "row 4: Now run and tell me the output blocks" {
  full blocked 'Now run `npm test` and tell me the output.'
}

@test "row 5: Run this to see the logs blocks" {
  full blocked 'Run this to see the logs: `tail -f app.log`'
}

@test "row 6: You can run passes, logged as unsure" {
  full unsure 'You can run `make` to build.'
  [ "$(last_field 5)" = "you-can-run" ]
}

@test "row 7: third person passes" {
  full clean 'Here is how it works: the hook will now run the check and restart the timer.'
}

@test "row 8: a needs-approval tag with no risky word is suspicious" {
  full suspicious '[you · needs-approval] npm test'
}

@test "a line-start imperative blocks" {
  full blocked 'Run `npm test`.'
  full blocked 'Execute `./deploy.sh`.'
  full blocked 'Restart it with `npm start`.'
  full blocked 'Rerun `make check`.'
  full blocked '**Run the tests:** `npm test`'
  full blocked $'Run the tests:\n\n```bash\nnpm test\n```'
}

@test "an opener before the imperative blocks" {
  local opener
  for opener in "Then" "Next," "First," "Finally," "Also" "2. " "3) Then" \
    "To verify," "To check," "To test," "To confirm," "To fix it,"; do
    full blocked "$opener run \`npm test\`."
  done
}

@test "a command the user runs yourself blocks" {
  full blocked 'It is ready, so run `./deploy.sh` yourself.'
  full blocked 'You should run `make seed` yourself.'
}

@test "a soft offer is unsure, not blocked" {
  full unsure 'You could run `make` to build.'
  full unsure 'If you want, run `make lint`.'
  full unsure 'Run `make lint` if you want the full list.'
  # near-miss: no concrete command
  full clean 'You can run it later.'
}

@test "third person, past tense and questions stay quiet" {
  full clean 'The hook will run `hw check` on each reply.'
  full clean 'CI runs `npm test` on every push.'
  full clean 'I ran `npm test` and it passed.'
  full clean 'I run `npm test` before each commit, so you do not have to run it yourself.'
  full clean 'I ran `npm test`, so there is no need to run `npm test` yourself.'
  full clean 'Run `npm test` before the merge?'
}

@test "run and restart as nouns stay quiet" {
  full clean 'Run time of `npm test` is 4 seconds.'
  full clean $'Run output:\n```\n12 passed\n```'
  full clean 'Restart policy is `always`.'
  full clean 'Execute permission was missing on `deploy.sh`.'
  full clean 'Running `npm test` took 4 seconds.'
}

@test "a command inside a fence stays quiet" {
  full clean $'The script now reads:\n```\nrun `npm test`\nTo verify, run `x`\n```'
}

@test "the how-to exemption still covers the new forms" {
  TRANSCRIPT="$BATS_TEST_DIRNAME/fixtures/claude-transcript-howto.jsonl"
  full exempt $'Run the deploy:\n```\nmake deploy\n```'
}

@test "plain rules take only the two clearest new forms" {
  plain blocked $'Run the tests:\n```\nnpm test\n```'
  plain blocked 'To verify, run `pytest -q`.'
  plain clean 'Run `npm test`.'
  plain clean 'To check, run `pytest -q`.'
  plain clean 'Then execute `./deploy.sh` yourself.'
  plain unsure 'You can run `make` to build.'
}

@test "text to paste after a blank line stays quiet" {
  full clean $'Paste this into the description field:\n\n```\nA small tool for tidy notes.\n```'
  # near-miss: a command to run after a blank line
  full blocked $'To add the permission, run this:\n\n```\nmake grant\n```'
}

@test "a command named only as an aside stays quiet" {
  full clean '4. Rerun the page test on a small screen (`WIDTH=390`) to see the fix.'
  full clean '1. **Restart this session** (or open `/hooks` once), then say "retry".'
  # near-miss: the command is below
  full blocked $'Run the full suite in your terminal (it takes `5m`):\n\n```\nmake test\n```'
}

@test "yourself in another clause stays quiet" {
  full clean 'I would prepare it and run `make dry-run`, but you would do the real publish yourself.'
  full clean 'When asked to run a command: that is what `no-homework` blocks. Reply "do it yourself".'
}

@test "an offer about something else is not logged as unsure" {
  full clean 'The run finished and `config.yml` was kept; say so if you want it removed.'
  full unsure $'If you want the full list, run it from the project folder:\n\n```\nmake list\n```'
}

@test "a you can run line is not blocked for a GUI word either" {
  TRANSCRIPT="$BATS_TEST_DIRNAME/fixtures/claude-transcript-gui.jsonl"
  full blocked 'Click the Save button.'
  full clean 'You can run it later: click the Save button when it is done.'
}

@test "a report that starts with run stays quiet" {
  full clean 'Run `npm test` passed: 12 of 12.'
  full clean 'Run `npm test` again: all green.'
  full clean 'Run `make` failed with exit 2, so I fixed the Makefile.'
  full clean 'First run `npm test` took 40s, the second 12s.'
  full clean $'Run all 40 tests, results below:\n```\n40 passed\n```'
  full clean 'Run the tests passed. I also tidied `deploy.sh`.'
  # near-miss: an order
  full blocked 'Run `npm test` again after the build.'
  full blocked $'Run this to see the output:\n```\nmake test\n```'
}

@test "if or when you run it yourself is not an order" {
  full clean 'If you run `make` yourself, you will see the same output.'
  full clean 'When you run `make` yourself it prints a warning.'
}

@test "a no in another clause does not hide a yourself order" {
  full blocked 'I couldn'"'"'t reach the server, so run `./deploy.sh` yourself.'
  full blocked 'The command is `make deploy`; run it yourself.'
}

@test "a bare or bold run blocks" {
  full blocked $'Run:\n```\nnpm test\n```'
  full blocked $'To verify, run:\n\n```\nnpm test\n```'
  full blocked '**Run** `npm test`.'
  full blocked 'Run tests with `npm test`.'
  plain blocked $'To verify, run:\n```\nnpm test\n```'
  plain blocked $'Run:\n```\nnpm test\n```'
}

@test "an if you want offer is unsure in every full-rule form" {
  full unsure 'If you want, run this: `make lint`'
  full unsure '1. Run `make lint` if you want.'
  # the strongest phrases still block
  full blocked 'If you want, please run `make lint`.'
}

@test "plain rules need a fence below the Run line" {
  plain clean $'Run the tests:\n- `npm test` covers the API'
}
