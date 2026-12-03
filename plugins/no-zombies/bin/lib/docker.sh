#!/usr/bin/env bash

# Docker containers: label them at start, remove them at clean. Sourced by
# bin/nz after common.sh and ledger.sh.
#
# `nz run` puts a one-file `docker` shim first on the PATH of the command it
# runs. The shim calls `nz docker-shim`, which adds `--label nz.session=<id>`
# to `docker run` and records the containers of `docker compose up`. `nz clean`
# then removes the containers of this session only; a container without the
# label is never listed, so a Decoy survives. With no docker, or a daemon that
# is down, every function here is a quiet no-op.
#
# Covered: `docker run`, `docker container run` and `docker compose ... up`,
# with the subcommand first. Not covered: global flags before the subcommand
# (`docker -H x run`), `docker create`, and an absolute path to docker
# (`/usr/bin/docker run`), which skips the shim: those containers stay
# unlabelled and are never removed.
# Labelling happens through the PATH shim set up by `nz run`, not in the
# PreToolUse hook; the hook only wraps the command in `nz run`.

NZ_DOCKER_LABEL_KEY="nz.session"
NZ_DOCKER_RECORDED=" "

# True for a session id that is safe in a label filter.
nz_docker_safe_session() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._-]+$ ]] && [[ "$1" != "." && "$1" != ".." ]]
}

# Create a shim dir with a `docker` script under $1 and print its path.
# Prints nothing (and fails) when docker is absent or the session id is unsafe.
nz_docker_make_shim() {
  local tmp="$1" real nz
  nz_docker_safe_session "${NZ_SESSION:-}" || return 1
  real="$(command -v docker)" || return 1
  nz="$NZ_BIN_DIR/nz"
  mkdir -p "$tmp/shim" || return 1
  {
    printf '#!/bin/sh\n'
    printf 'NZ_DOCKER_REAL=%q exec %q docker-shim "$@"\n' "$real" "$nz"
  } > "$tmp/shim/docker" || return 1
  chmod 700 "$tmp/shim/docker" || return 1
  printf '%s\n' "$tmp/shim"
}

# nz_docker_record_new <real docker> <ids before up> <compose options...>
# Append the project's containers that are not in the before list to the
# Ledger (`compose up` has no label flag). One that existed before is not
# ours (a Decoy). Each id is recorded once per shim run (NZ_DOCKER_RECORDED).
nz_docker_record_new() {
  local real="$1" before="$2" id after
  shift 2
  after="$("$real" "$@" ps -aq 2>/dev/null)"
  for id in $after; do
    [[ "$id" =~ ^[0-9a-f]+$ ]] || continue
    case " $(printf '%s ' "$before")" in *" $id "*) continue ;; esac
    case "$NZ_DOCKER_RECORDED" in *" $id "*) continue ;; esac
    NZ_DOCKER_RECORDED+="$id "
    nz_ledger_append container "$id" - - "docker compose up" "$(date +%s)" Owned 2>/dev/null
  done
}

# nz docker-shim <docker args>: run the real docker with the session label.
#   docker run ...          -> docker run --label nz.session=<id> ...
#   docker compose ... up   -> run it, then record the project's containers
# Anything else passes through. Returns or execs with the real exit code.
nz_docker_shim() {
  local real="${NZ_DOCKER_REAL:-}"
  if [[ -z "$real" || ! -x "$real" ]]; then
    printf '%s\n' "nz: no real docker to run" >&2
    return 127
  fi
  if ! nz_docker_safe_session "${NZ_SESSION:-}"; then
    exec "$real" "$@"
  fi
  local label="--label=$NZ_DOCKER_LABEL_KEY=$NZ_SESSION"

  if [[ "${1:-}" == "run" ]]; then
    shift
    exec "$real" run "$label" "$@"
  fi
  if [[ "${1:-}" == "container" && "${2:-}" == "run" ]]; then
    shift 2
    exec "$real" container run "$label" "$@"
  fi

  if [[ "${1:-}" == "compose" ]]; then
    # Collect the options before `up`, so `ps` can use the same project.
    local -a pre=(compose) all=("$@")
    # `up` counts only as the first non-option token; the value of a known
    # option (`-p up`, `-f up`) is skipped.
    local arg found=0 skip=0
    shift
    for arg in "$@"; do
      if [[ $skip -eq 1 ]]; then
        skip=0
      else
        case "$arg" in
          -f | -p | --file | --project-name | --profile | --env-file | --project-directory) skip=1 ;;
          -*) ;;
          up) found=1; break ;;
          *) break ;;
        esac
      fi
      pre+=("$arg")
    done
    if [[ $found -eq 1 ]]; then
      local rc before pid
      before="$("$real" "${pre[@]}" ps -aq 2>/dev/null)"
      # Run `up` in the background and record while it runs: a foreground
      # `up` blocks until `nz clean` kills it, so recording after it returns
      # would be too late.
      "$real" "${all[@]}" <&0 &
      pid=$!
      while kill -0 "$pid" 2>/dev/null; do
        nz_docker_record_new "$real" "$before" "${pre[@]}"
        sleep 1
      done
      wait "$pid"
      rc=$?
      nz_docker_record_new "$real" "$before" "${pre[@]}"
      return "$rc"
    fi
  fi
  exec "$real" "$@"
}

# Remove this session's containers: those carrying its label plus the ids
# `compose up` recorded in the Ledger (passed as arguments). `docker stop -t 5`,
# then `docker rm`, then a re-check by id. Returns 1 when docker is absent, its
# daemon is down, the session id is unsafe or a container is still there (the caller keeps the Ledger
# lines for a later sweep), 0 otherwise.
nz_docker_clean() {
  command -v docker >/dev/null 2>&1 || return 1
  nz_docker_safe_session "${NZ_SESSION:-}" || return 1
  local listed id
  listed="$(docker ps -aq --filter "label=$NZ_DOCKER_LABEL_KEY=$NZ_SESSION" 2>/dev/null)" || return 1
  local ids=" "
  for id in $listed "$@"; do
    [[ "$id" =~ ^[0-9a-f]+$ ]] || continue
    case "$ids" in
      *" $id "*) ;;
      *) ids+="$id " ;;
    esac
  done
  [[ "$ids" != " " ]] || return 0
  # shellcheck disable=SC2086  # reason: ids is a list of hex container ids
  docker stop -t 5 $ids >/dev/null 2>&1
  # shellcheck disable=SC2086  # reason: same list of hex container ids, split on purpose
  docker rm $ids >/dev/null 2>&1
  # Prove it: any id still listed means the clean failed, keep its Ledger line.
  local f="" left
  for id in $ids; do f+=" --filter id=$id"; done
  # shellcheck disable=SC2086  # reason: f is a list of filter flags
  left="$(docker ps -aq $f 2>/dev/null)" || return 1
  [[ -z "$left" ]] || return 1
  return 0
}
