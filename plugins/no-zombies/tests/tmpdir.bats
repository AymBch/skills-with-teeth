#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="tmpdir-session-$$"
  export TMPDIR="$BATS_TEST_TMPDIR/sys"
  mkdir -p "$TMPDIR"
  LEDGER="$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
}

teardown() {
  kill_tracked
}

session_dir() {
  awk -F'\t' '$1 == "tmpdir" { print $5 }' "$LEDGER"
}

@test "mktemp inside a wrapped command lands in the session dir" {
  run "$NZ" run -- bash -c 'mktemp "$TMPDIR/nz.XXXXXX"'
  [ "$status" -eq 0 ]
  local dir
  dir="$(session_dir)"
  [ -n "$dir" ]
  [ -d "$dir" ]
  case "$output" in "$dir"/*) ;; *) false ;; esac
}

@test "clean deletes the session dir and its Ledger line" {
  "$NZ" run -- bash -c 'mktemp >/dev/null'
  local dir
  dir="$(session_dir)"
  [ -d "$dir" ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ ! -e "$dir" ]
  [ -z "$(session_dir)" ]
}

@test "clean never follows a symlink inside the dir and leaves a Decoy alone" {
  local decoy_dir="$BATS_TEST_TMPDIR/decoy" decoy pid dir
  mkdir -p "$decoy_dir"
  printf 'keep me\n' > "$decoy_dir/file"
  decoy="$decoy_dir/file"
  pid="$(start_decoy)"
  "$NZ" run -- bash -c 'mktemp >/dev/null; ln -s "$1" "$TMPDIR/link"; ln -s "$2" "$TMPDIR/dirlink"' _ "$decoy" "$decoy_dir"
  dir="$(session_dir)"
  [ -L "$dir/link" ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ ! -e "$dir" ]
  [ -f "$decoy" ]
  [ "$(cat "$decoy")" = "keep me" ]
  kill -0 "$pid"
}

@test "clean does not delete a Ledger path that is not a session dir" {
  local other="$BATS_TEST_TMPDIR/precious" dir
  mkdir -p "$other"
  touch "$other/file"
  "$NZ" run -- true
  dir="$(session_dir)"
  sed -i.bak "s#$dir#$other#" "$LEDGER"
  rm -f "$LEDGER.bak"
  run "$NZ" clean
  [ -f "$other/file" ]
}

@test "the dir is kept while a Kept process runs, deleted after release and clean" {
  local f="$LEDGER" i=0 pid dir
  ("$NZ" run -- sleep 600 >/dev/null 2>&1 3>&- &)
  while [ -z "$(ledger_process_pid "$f" 2>/dev/null)" ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  pid="$(ledger_process_pid "$f")"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  dir="$(session_dir)"
  [ -d "$dir" ]
  run "$NZ" keep "$pid" "dev server"
  [ "$status" -eq 0 ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ -d "$dir" ]
  kill -0 "$pid"
  run "$NZ" release "$pid"
  run "$NZ" clean
  [ ! -e "$dir" ]
}

@test "the tmpdir Ledger line has - in its PID, start and PGID fields" {
  "$NZ" run -- true
  [ "$(awk -F'\t' '$1 == "tmpdir" { print $2 $3 $4 }' "$LEDGER")" = "---" ]
}

@test "the dir is kept while a Kept process with an empty Ledger command field runs" {
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  source "$BATS_TEST_DIRNAME/../bin/lib/proc.sh"
  "$NZ" run -- true
  local dir pid
  dir="$(session_dir)"
  [ -d "$dir" ]
  pid="$( set -m; sleep 600 >/dev/null 2>&1 3>&- & echo $! )"
  printf '%s\n' "$pid" >> "$NZ_TEST_PID_FILE"
  nz_ledger_append process "$pid" "$(nz_proc_start_time "$pid")" "$pid" "" "$(date +%s)" "Kept:dev server"
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ -d "$dir" ]
}

# A tmpdir line with an empty start field, as a hand-edited or older Ledger
# may hold. Prints the session dir it records.
seed_tmpdir_line_with_empty_field() {
  source "$BATS_TEST_DIRNAME/../bin/lib/common.sh"
  source "$BATS_TEST_DIRNAME/../bin/lib/ledger.sh"
  local dir
  dir="$(mktemp -d "$TMPDIR/nz-session.XXXXXX")"
  chmod 0700 "$dir"
  nz_ledger_append tmpdir - "" - "$dir" "$(date +%s)" Owned
  printf '%s\n' "$dir"
}

@test "clean deletes a session dir whose Ledger line has an empty field" {
  local dir
  dir="$(seed_tmpdir_line_with_empty_field)"
  [ -d "$dir" ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ ! -e "$dir" ]
}

@test "a wrapped command reuses the session dir whose Ledger line has an empty field" {
  local dir
  dir="$(seed_tmpdir_line_with_empty_field)"
  run "$NZ" run -- bash -c 'printf "%s\n" "$TMPDIR"'
  [ "$status" -eq 0 ]
  [ "$output" = "$dir" ]
}
