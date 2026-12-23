#!/usr/bin/env bats

# scripts/fp-check on a small hand-written transcript folder.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  DIR="$BATS_TEST_TMPDIR/transcripts"
  mkdir -p "$DIR/subagents"
  turn "$DIR/a.jsonl" cli "how do I deploy?" 'Now run `make deploy`.'
  turn "$DIR/a.jsonl" cli "fix the tests" 'All done. Now run `make test` and look at every one of the results.'
  turn "$DIR/a.jsonl" cli "thanks" 'You are welcome.'
  turn "$DIR/b.jsonl" sdk-cli "fix the tests" 'Now run `make test`.'
  turn "$DIR/c.jsonl" sdk-other "tidy the notes" 'The notes are tidy.'
  turn "$DIR/subagents/d.jsonl" cli "look around" 'Now run `make test`.'
}

# turn <file> <entrypoint> <prompt> <reply>: append one prompt and its reply.
turn() {
  printf '{"type":"user","entrypoint":"%s","message":{"role":"user","content":"%s"}}\n' "$2" "$3" >>"$1"
  printf '{"type":"assistant","entrypoint":"%s","message":{"id":"m","role":"assistant","content":[{"type":"text","text":"%s"}]}}\n' "$2" "$4" >>"$1"
}

@test "fp-check counts interactive final replies before and after" {
  run "$REPO/scripts/fp-check" "$DIR" --base HEAD
  [ "$status" -eq 0 ]
  grep -Fq 'Replies checked: 4 of 4 interactive ones.' <<<"$output"
  grep -Fq 'Left out: 1 headless, 0 repeated.' <<<"$output"
  grep -Eq '^blocked +1 +1$' <<<"$output"
  grep -Eq '^clean +2 +2$' <<<"$output"
  grep -Eq '^exempt +1 +1$' <<<"$output"
}

@test "fp-check samples and rejects bad arguments" {
  run "$REPO/scripts/fp-check" "$DIR" --base HEAD --sample 1
  [ "$status" -eq 0 ]
  grep -Fq 'Replies checked: 1 of 4' <<<"$output"
  run "$REPO/scripts/fp-check"
  [ "$status" -eq 2 ]
  run "$REPO/scripts/fp-check" "$DIR/missing"
  [ "$status" -eq 2 ]
}
