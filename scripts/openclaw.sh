#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
OPENCLAW_DIR="$ROOT/docker/openclaw"
SETUP="$OPENCLAW_DIR/scripts/docker/setup.sh"
SOURCE_DIR="$ROOT/packages/openclaw"

DATA_ROOT="${OPENCLAW_DATA_ROOT:-$HOME/Projects/AI}"
export OPENCLAW_CONFIG_DIR="${OPENCLAW_CONFIG_DIR:-$DATA_ROOT/.openclaw}"
export OPENCLAW_WORKSPACE_DIR="${OPENCLAW_WORKSPACE_DIR:-$OPENCLAW_CONFIG_DIR/workspace}"
export OPENCLAW_AUTH_PROFILE_SECRET_DIR="${OPENCLAW_AUTH_PROFILE_SECRET_DIR:-$DATA_ROOT/.openclaw-auth-profile-secrets}"
export OPENCLAW_IMAGE="${OPENCLAW_IMAGE:-ghcr.io/openclaw/openclaw:latest}"
export OPENCLAW_TZ="${OPENCLAW_TZ:-Pacific/Honolulu}"
OPENCLAW_ENV_FILE="${OPENCLAW_ENV_FILE:-$DATA_ROOT/openclaw/.env}"
export OPENCLAW_SOURCE_DIR="${OPENCLAW_SOURCE_DIR:-$SOURCE_DIR}"

expand_path() {
  path=$1
  case "$path" in
    "~")
      path=$HOME
      ;;
    "~/"*)
      path=$HOME/${path#~/}
      ;;
  esac
  case "$path" in
    /*) ;;
    *) path=$(pwd)/$path ;;
  esac
  printf '%s\n' "$path"
}

OPENCLAW_ENV_FILE=$(expand_path "$OPENCLAW_ENV_FILE")
export OPENCLAW_ENV_FILE
OPENCLAW_ENV_DIR=$(dirname "$OPENCLAW_ENV_FILE")

print_paths() {
  printf 'OpenClaw compose:   %s\n' "$OPENCLAW_DIR"
  printf 'OpenClaw config:    %s\n' "$OPENCLAW_CONFIG_DIR"
  printf 'OpenClaw workspace: %s\n' "$OPENCLAW_WORKSPACE_DIR"
  printf 'OpenClaw secrets:   %s\n' "$OPENCLAW_AUTH_PROFILE_SECRET_DIR"
  printf 'OpenClaw env file:  %s\n' "$OPENCLAW_ENV_FILE"
  printf 'OpenClaw image:     %s\n' "$OPENCLAW_IMAGE"
  printf 'OpenClaw timezone:  %s\n' "$OPENCLAW_TZ"
}

ensure_stack() {
  if [ ! -f "$OPENCLAW_DIR/docker-compose.yml" ] || [ ! -f "$SETUP" ]; then
    echo "OpenClaw Docker files are missing from $OPENCLAW_DIR." >&2
    exit 1
  fi
}

require_env_file() {
  if [ ! -f "$OPENCLAW_ENV_FILE" ]; then
    echo "Missing OpenClaw env file: $OPENCLAW_ENV_FILE" >&2
    echo "Run: pnpm openclaw:setup" >&2
    exit 1
  fi
}

run_setup() {
  ensure_stack
  print_paths
  mkdir -p "$OPENCLAW_CONFIG_DIR" "$OPENCLAW_WORKSPACE_DIR" "$OPENCLAW_AUTH_PROFILE_SECRET_DIR" "$OPENCLAW_ENV_DIR"
  cd "$OPENCLAW_DIR"
  exec bash "$SETUP" "$@"
}

run_compose() {
  ensure_stack
  require_env_file
  cd "$OPENCLAW_DIR"

  extra=0
  sandbox=0
  [ -f "$OPENCLAW_DIR/docker-compose.extra.yml" ] && extra=1
  [ -f "$OPENCLAW_DIR/docker-compose.sandbox.yml" ] && sandbox=1

  if [ "$extra" -eq 1 ] && [ "$sandbox" -eq 1 ]; then
    exec docker compose --env-file "$OPENCLAW_ENV_FILE" \
      -f "$OPENCLAW_DIR/docker-compose.yml" \
      -f "$OPENCLAW_DIR/docker-compose.extra.yml" \
      -f "$OPENCLAW_DIR/docker-compose.sandbox.yml" \
      "$@"
  elif [ "$extra" -eq 1 ]; then
    exec docker compose --env-file "$OPENCLAW_ENV_FILE" \
      -f "$OPENCLAW_DIR/docker-compose.yml" \
      -f "$OPENCLAW_DIR/docker-compose.extra.yml" \
      "$@"
  elif [ "$sandbox" -eq 1 ]; then
    exec docker compose --env-file "$OPENCLAW_ENV_FILE" \
      -f "$OPENCLAW_DIR/docker-compose.yml" \
      -f "$OPENCLAW_DIR/docker-compose.sandbox.yml" \
      "$@"
  else
    exec docker compose --env-file "$OPENCLAW_ENV_FILE" \
      -f "$OPENCLAW_DIR/docker-compose.yml" \
      "$@"
  fi
}

cmd="${1:-setup}"
shift || true
if [ "${1:-}" = "--" ]; then
  shift
fi

case "$cmd" in
  paths)
    print_paths
    ;;
  setup)
    run_setup "$@"
    ;;
  compose)
    run_compose "$@"
    ;;
  *)
    echo "Usage: sh scripts/openclaw.sh [setup|paths|compose] [args]" >&2
    exit 1
    ;;
esac
