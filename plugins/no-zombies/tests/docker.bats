#!/usr/bin/env bats

# Containers (ticket 07): `nz run` labels `docker run` / `docker compose up`
# with the session, `nz clean` removes only labelled containers.
#
# Two groups. The "stub" tests put a fake `docker` first on PATH, so they run
# everywhere and prove the argv the CLI builds. The "real docker" tests start
# real containers and skip with a reason when there is no docker, no daemon or
# no local image (the macOS CI runner has none). Only the tests whose names
# start with "real docker:" need a running docker daemon; the "stub:" tests and
# "clean succeeds with no docker on PATH" need none.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export NZ_SESSION="docker-session-$$"
  WORK="$BATS_TEST_TMPDIR/work"
  STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$WORK" "$STUB_DIR/bin" "$STUB_DIR/c"
  REAL_PATH="$PATH"
}

# Remove only what this test created: containers whose ids it recorded, then
# tracked processes and pid files.
teardown() {
  local id f pid
  if [ -n "${REAL_DOCKER_IDS:-}" ]; then
    for id in $REAL_DOCKER_IDS; do
      PATH="$REAL_PATH" docker rm -f "$id" >/dev/null 2>&1 || true
    done
  fi
  for f in "$WORK"/*.pid; do
    [ -f "$f" ] || continue
    pid="$(cut -d' ' -f1 "$f")"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -KILL "$pid" 2>/dev/null || true
  done
  kill_tracked
}

# A fake docker. State: one file per container in $STUB_DIR/c, holding its
# arguments; $STUB_DIR/log records stop/rm calls. Supports run, compose up,
# compose ps -aq, ps -aq --filter label=K=V, stop and rm.
make_stub() {
  cat > "$STUB_DIR/bin/docker" <<'EOF'
#!/bin/bash
d="$STUB_DIR_PATH"
case "$1" in
  run | container)
    n=$(( $(ls "$d/c" | wc -l) + 1 ))
    id="$(printf '%012x' "$n")"
    printf '%s\n' "$*" > "$d/c/$id"
    ;;
  compose)
    if [[ " $* " == *" up "* ]]; then
      n=$(( $(ls "$d/c" | wc -l) + 1 ))
      id="$(printf '%012x' "$n")"
      printf 'compose %s\n' "$*" > "$d/c/$id"
      # a foreground up blocks until it is killed
      if [ -n "$STUB_UP_BLOCK" ]; then sleep 30; fi
    elif [[ " $* " == *" ps "* ]]; then
      grep -l '^compose' "$d"/c/* 2>/dev/null | while read -r f; do basename "$f"; done
    fi
    ;;
  ps)
    for f in "$d"/c/*; do
      [ -f "$f" ] || continue
      case "$4" in
        id=*) [ "$(basename "$f")" = "${4#id=}" ] && basename "$f" ;;
        *) grep -q -- "--$4" "$f" && basename "$f" ;;
      esac
    done
    ;;
  stop)
    shift
    echo "stop $*" >> "$d/log"
    ;;
  rm)
    shift
    echo "rm $*" >> "$d/log"
    [ -n "$STUB_RM_FAIL" ] && exit 1
    for id in "$@"; do rm -f "$d/c/$id"; done
    ;;
esac
exit 0
EOF
  chmod +x "$STUB_DIR/bin/docker"
  export STUB_DIR_PATH="$STUB_DIR"
  export PATH="$STUB_DIR/bin:$PATH"
}

@test "stub: docker run inside nz run gets the session label" {
  make_stub
  run "$NZ" run -- docker run -d busybox sleep 600
  [ "$status" -eq 0 ]
  grep -q -- "--label=nz.session=$NZ_SESSION" "$STUB_DIR"/c/*
}

@test "stub: nz clean stops then removes labelled containers, keeps unlabelled Decoy" {
  make_stub
  "$NZ" run -- docker run -d busybox sleep 600
  docker run -d busybox sleep 600   # Decoy: started outside nz, no label
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 2 ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 1 ]
  [ -z "$(grep -l -- "--label" "$STUB_DIR"/c/*)" ]
  [ "$(sed -n 1p "$STUB_DIR/log" | cut -d" " -f1-3)" = "stop -t 5" ]
  [ "$(sed -n 2p "$STUB_DIR/log" | cut -d' ' -f1)" = "rm" ]
}

@test "stub: containers of another session are not removed" {
  make_stub
  NZ_SESSION="other-session-$$" "$NZ" run -- docker run -d busybox sleep 600
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 1 ]
  [ ! -f "$STUB_DIR/log" ]
}

@test "stub: docker compose up inside nz run is recorded and cleaned" {
  make_stub
  "$NZ" run -- docker compose -f x.yml up -d
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 1 ]
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 0 ]
}

@test "stub: compose up records only containers new after up, a pre-existing one is a Decoy" {
  make_stub
  printf 'compose pre-existing\n' > "$STUB_DIR/c/0000000000aa"   # Decoy: project container from before
  "$NZ" run -- docker compose -f x.yml up -d
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 2 ]
  ! grep -q "0000000000aa" "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ -f "$STUB_DIR/c/0000000000aa" ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 1 ]
}

@test "stub: a foreground compose up is recorded while it blocks, so clean removes it" {
  make_stub
  STUB_UP_BLOCK=1 "$NZ" run -- docker compose up >/dev/null 2>&1 &
  local i
  for i in $(seq 1 100); do
    grep -q '^container' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv" 2>/dev/null && break
    sleep 0.1
  done
  grep -q '^container' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  run "$NZ" clean
  [ "$status" -eq 0 ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 0 ]
}

@test "stub: when rm fails the Ledger keeps the container for a later sweep" {
  make_stub
  "$NZ" run -- docker compose up -d
  STUB_RM_FAIL=1 run "$NZ" clean
  [ "$status" -eq 0 ]
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 1 ]
  grep -q '^container' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
  run "$NZ" clean
  [ "$(ls "$STUB_DIR/c" | wc -l)" -eq 0 ]
  ! grep -q '^container' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
}

@test "stub: the PreToolUse hook's rewritten command labels docker run through the shim" {
  make_stub
  local out cmd
  out="$(printf '{"session_id":"%s","tool_name":"Bash","tool_input":{"command":"docker run -d busybox sleep 600"}}' "$NZ_SESSION" \
    | "$(dirname "$NZ")/../hooks/pre-tool-use.sh")"
  [[ "$out" == *"run -- bash -c"* ]]
  cmd="$(printf '%s' "$out" | sed -n 's/.*"updatedInput":{"command":"\(.*\)"}.*/\1/p')"
  [ -n "$cmd" ]
  # the command string is JSON-escaped: undo \" and \\ before running it
  cmd="$(printf '%s' "$cmd" | sed 's/\\"/"/g; s/\\\\/\\/g')"
  eval "$cmd"
  grep -q -- "--label=nz.session=$NZ_SESSION" "$STUB_DIR"/c/*
}

@test "stub: a failing daemon leaves clean quiet and the Ledger entry for later" {
  make_stub
  "$NZ" run -- docker compose up -d
  printf '#!/bin/sh\nexit 1\n' > "$STUB_DIR/bin/docker"
  run "$NZ" clean
  [ "$status" -eq 0 ]
  grep -q '^container' "$XDG_STATE_HOME/no-zombies/$NZ_SESSION.tsv"
}

@test "clean succeeds with no docker on PATH" {
  local bin="$BATS_TEST_TMPDIR/nodocker"
  mkdir -p "$bin"
  for t in id true bash env sleep date mktemp mkfifo rm cat mv ps kill dirname basename awk sed tr stat mkdir chmod head wc ls; do
    p="$(command -v "$t")" && ln -s "$p" "$bin/$t"
  done
  PATH="$bin" run "$BASH" "$NZ" clean
  [ "$status" -eq 0 ]
  PATH="$bin" run "$BASH" "$NZ" run -- sleep 0
  [ "$status" -eq 0 ]
}

# Print a locally present image that has `sleep`, or nothing.
real_image() {
  local img
  img="$(docker image ls --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | grep -v '<none>' | head -n 1)"
  [ -n "$img" ] || return 1
  docker run --rm --entrypoint sleep "$img" 0 >/dev/null 2>&1 || return 1
  printf '%s\n' "$img"
}

need_real_docker() {
  command -v docker >/dev/null || skip "docker is not installed"
  docker ps -q >/dev/null 2>&1 || skip "docker daemon is not reachable"
  IMAGE="$(real_image)" || skip "no local docker image with sleep (nothing is pulled in tests)"
}

@test "real docker: labelled container removed, unlabelled Decoy and Decoy server survive" {
  need_real_docker
  local lab decoy srv
  # --entrypoint sleep, as real_image checked it: an image with its own
  # entrypoint would treat "sleep 600" as arguments and exit at once.
  lab="$("$NZ" run -- docker run -d --entrypoint sleep "$IMAGE" 600)"
  REAL_DOCKER_IDS="$lab"
  decoy="$(docker run -d --entrypoint sleep "$IMAGE" 600)"
  REAL_DOCKER_IDS="$REAL_DOCKER_IDS $decoy"
  [ -n "$(docker ps -q --filter "id=$decoy")" ]
  srv="$(start_decoy)"

  run "$NZ" clean
  [ "$status" -eq 0 ]

  [ -z "$(docker ps -aq --filter "id=$lab")" ]
  [ -n "$(docker ps -q --filter "id=$decoy")" ]
  kill -0 "$srv"
}
