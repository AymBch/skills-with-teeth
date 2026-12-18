#!/usr/bin/env bash

# The Track record (ADR 0011, 0014): one tab-separated file per user.
# Fields: date (epoch), project, task, tag, size, low, high (minutes), actual
# (minutes or -), source, sessions, state (open, done), mode (interactive or
# headless, from `est mode` when the row is written; a row without it, written
# before the column existed, reads as interactive). Estimates ignore the mode.

EST_RECORD_HEADER='# date	project	task	tag	size	low	high	actual	source	sessions	state	mode'

# Create the state dir (0700) and the Track record if needed. Refuse a dir or
# file that is not the user's or that others can write, so a forged record
# can't feed the estimates.
est_state_init() {
  local dir file mode path
  dir="$(est_state_dir)"
  file="$(est_record_path)"
  if [ ! -d "$dir" ]; then
    mkdir -p "$dir" || est_die "cannot create $dir"
    chmod 700 "$dir" || est_die "cannot set permissions on $dir"
  fi
  for path in "$dir" "$file"; do
    [ -e "$path" ] || continue
    [ -O "$path" ] || est_die "$path is not yours; refusing to use it"
    # shellcheck disable=SC2012  # reason: one known path, only the mode is read; stat differs on BSD and GNU
    mode="$(ls -ld "$path" | cut -c1-10)"
    case "$mode" in
      ?????w????|????????w?) est_die "others can write $path; run chmod go-w on it" ;;
    esac
  done
  if [ ! -f "$file" ]; then
    printf '%s\n' "$EST_RECORD_HEADER" > "$file" || est_die "cannot write $file"
    chmod 600 "$file"
  fi
}

# Take the record lock (a dir), breaking one left over for over a minute.
est_lock() {
  local lock tries=0
  lock="$(est_state_dir)/lock"
  while ! mkdir "$lock" 2>/dev/null; do
    if [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
      rmdir "$lock" 2>/dev/null
      continue
    fi
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || est_die "the Track record is locked ($lock)"
    sleep 0.1
  done
}

est_unlock() {
  rmdir "$(est_state_dir)/lock" 2>/dev/null
}

# Rewrite the Track record through an awk program under the lock. The program
# gets every data line (header excluded) and prints the lines to keep. Extra
# arguments are passed to awk (for -v).
est_record_rewrite() {
  local program="$1" file tmp
  shift
  file="$(est_record_path)"
  tmp="$file.tmp.$$"
  est_lock
  if { printf '%s\n' "$EST_RECORD_HEADER"; grep -v '^#' "$file" | LC_ALL=C awk -F '\t' -v OFS='\t' "$@" "$program"; } > "$tmp"; then
    mv "$tmp" "$file"
  else
    rm -f "$tmp"
    est_unlock
    est_die "cannot update $file"
  fi
  est_unlock
}

# Print the latest open entry of a task in a project (one line, or nothing).
est_record_find_open() {
  grep -v '^#' "$(est_record_path)" | LC_ALL=C awk -F '\t' -v p="$1" -v t="$2" \
    '$2 == p && $3 == t && $11 == "open" { line = $0 } END { if (line != "") print line }'
}
