#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

IMAGE="${HERMES_IMAGE:-nousresearch/hermes-agent:latest}"
NAME="${HERMES_CONTAINER:-hermes}"
DATA="${HERMES_DATA_DIR:-$HOME/Projects/AI/.hermes}"
VOLUME_NAME="${HERMES_VOLUME:-hermes-data}"
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
VOLUME_COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.volume.yml"
SERVICE=hermes
USE_VOLUME=0

HERMES_UID=$(id -u)
HERMES_GID=$(id -g)
export HERMES_IMAGE="$IMAGE" HERMES_CONTAINER="$NAME" HERMES_DATA_DIR="$DATA" HERMES_VOLUME="$VOLUME_NAME"
export HERMES_UID HERMES_GID

ensure_data_dir() {
  mkdir -p "$DATA"
}

compose() {
  if [ "$USE_VOLUME" = 1 ]; then
    docker compose -f "$COMPOSE_FILE" -f "$VOLUME_COMPOSE_FILE" "$@"
  else
    docker compose -f "$COMPOSE_FILE" "$@"
  fi
}

container_running() {
  docker ps --format '{{.Names}}' | grep -qx "$NAME"
}

container_exists() {
  docker ps -a --format '{{.Names}}' | grep -qx "$NAME"
}

legacy_container() {
  container_exists && [ -z "$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$NAME")" ]
}

# Keep using the named volume when the existing container was started on it.
detect_volume() {
  mount_type=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/opt/data"}}{{.Type}}{{end}}{{end}}' "$NAME" 2>/dev/null || true)
  if [ "$mount_type" = volume ]; then
    USE_VOLUME=1
  fi
}

one_shot() {
  ensure_data_dir
  compose run --rm "$SERVICE" "$@"
}

run_hermes() {
  if container_running; then
    docker exec -it "$NAME" hermes "$@"
  else
    one_shot "$@"
  fi
}

run_hermes_nontty() {
  if container_running; then
    docker exec "$NAME" hermes "$@"
  else
    ensure_data_dir
    compose run --rm -T "$SERVICE" "$@"
  fi
}

run_hermes_stdin() {
  run_hermes_nontty "$@"
}

mcp_configured() {
  run_hermes_nontty mcp get "$1" >/dev/null 2>&1
}

add_mcp_server() {
  server="$1"
  shift
  if mcp_configured "$server"; then
    echo "MCP already configured: $server"
    return 0
  fi
  echo "Adding MCP: $server"
  printf 'Y\n' | run_hermes_stdin mcp add "$server" "$@"
  if ! mcp_configured "$server"; then
    echo "Failed to add MCP: $server" >&2
    exit 1
  fi
}

run_gateway() {
  ensure_data_dir
  if legacy_container; then
    echo "Replacing the old docker run container $NAME with the Compose service."
    docker stop "$NAME" >/dev/null
    docker rm "$NAME" >/dev/null
  fi
  compose up -d "$@" "$SERVICE"
}

set_env() {
  key=$1
  value=$2
  file="$DATA/.env"
  [ -f "$file" ] || (umask 077 && : >"$file")
  tmp=$(mktemp "$DATA/.env.XXXXXX")
  grep -v "^$key=" "$file" >"$tmp" || true
  printf '%s=%s\n' "$key" "$value" >>"$tmp"
  chmod 600 "$tmp"
  mv "$tmp" "$file"
}

cmd="${1:-}"
shift || true

case "$cmd" in
  docker-check | init | data-wipe | logs-file | volume-create | start-volume | setup-volume | image-version | rmi) ;;
  *) detect_volume ;;
esac

case "$cmd" in
  docker-check)
    docker version
    docker compose version
    ;;
  init)
    ensure_data_dir
    echo "Hermes data directory: $DATA"
    ;;
  pull)
    compose pull "$SERVICE"
    ;;
  setup)
    one_shot setup
    ;;
  setup-portal)
    one_shot setup --portal
    ;;
  gateway-setup)
    one_shot gateway setup
    ;;
  start)
    run_gateway
    ;;
  ps)
    docker ps --filter "name=^$NAME\$"
    ;;
  logs)
    docker logs --tail 50 "$NAME"
    ;;
  logs-follow)
    docker logs -f "$NAME"
    ;;
  version)
    docker exec "$NAME" hermes --version
    ;;
  doctor)
    docker exec "$NAME" hermes doctor
    ;;
  status)
    docker exec "$NAME" hermes status --full
    ;;
  chat)
    one_shot chat
    ;;
  cli)
    docker exec -it "$NAME" /opt/hermes/.venv/bin/hermes
    ;;
  cursor-plugin)
    run_hermes plugins install cursor-provider
    ;;
  cursor-auth)
    run_hermes auth add cursor
    ;;
  model)
    run_hermes model
    ;;
  mcp-add)
    add_mcp_server fetch --command uvx --args mcp-server-fetch
    add_mcp_server playwright --command npx --args -y @playwright/mcp@latest --headless
    run_hermes_nontty config set mcp_servers.playwright.idle_timeout_seconds 900
    run_hermes_nontty config set mcp_servers.playwright.max_lifetime_seconds 86400
    run_hermes_nontty mcp test fetch
    run_hermes_nontty mcp test playwright
    echo "MCPs ready: fetch, playwright"
    echo "Start a new Hermes session, or run /reload mcp in an open session."
    ;;
  mcp-list)
    run_hermes_nontty mcp list
    ;;
  mcp-test)
    run_hermes_nontty mcp test fetch
    run_hermes_nontty mcp test playwright
    ;;
  web-extract-firecrawl)
    run_hermes_nontty config set web.extract_backend firecrawl
    echo "web.extract_backend=$(run_hermes_nontty config get web.extract_backend)"
    echo "Firecrawl is the extract backend. Search can stay on DuckDuckGo."
    if container_running; then
      echo "Restart the gateway so a running session picks this up: pnpm hermes:restart"
    fi
    ;;
  slack-manifest)
    run_hermes_nontty slack manifest --agent-view --write
    ;;
  logs-file)
    tail -F "$DATA/logs/gateways/default/current"
    ;;
  compose-up)
    run_gateway
    ;;
  compose-logs)
    compose logs -f "$SERVICE"
    ;;
  compose-pull)
    compose pull "$SERVICE"
    ;;
  compose-upgrade | upgrade)
    compose pull "$SERVICE"
    run_gateway --force-recreate
    ;;
  webapp-enable)
    ensure_data_dir
    run_hermes_nontty config set webapp.enabled true
    run_hermes_nontty config set webapp.host 0.0.0.0
    run_hermes_nontty config set webapp.port 9120
    run_hermes_nontty config set webapp.public_url "http://localhost:9120"
    run_gateway --force-recreate
    echo "Webapp enabled at http://localhost:9120"
    ;;
  webapp-start)
    run_gateway --force-recreate
    ;;
  webapp-password)
    username="${HERMES_WEBAPP_USER:-admin}"
    if container_running; then
      docker exec -it "$NAME" hermes webapp password --username "$username"
      run_gateway --force-recreate
      echo "Webapp password set. Open http://localhost:9120 and sign in as $username"
    else
      one_shot webapp password --username "$username"
      echo "Webapp password set. Start the Webapp with: pnpm hermes:webapp:start"
    fi
    ;;
  webapp-auth)
    docker exec -it "$NAME" hermes auth add nous
    ;;
  webapp-register)
    docker exec "$NAME" hermes webapp register --public-url "${HERMES_WEBAPP_URL:-http://localhost:9120}"
    ;;
  api-start)
    ensure_data_dir
    API_SERVER_KEY="${API_SERVER_KEY:-$(openssl rand -hex 32)}"
    if [ "${#API_SERVER_KEY}" -lt 8 ]; then
      echo "API_SERVER_KEY must be at least 8 characters." >&2
      exit 1
    fi
    if [ "$USE_VOLUME" = 1 ]; then
      run_hermes_nontty config set API_SERVER_ENABLED true
      run_hermes_nontty config set API_SERVER_HOST 0.0.0.0
      run_hermes_nontty config set API_SERVER_KEY "$API_SERVER_KEY"
    else
      set_env API_SERVER_ENABLED true
      set_env API_SERVER_HOST 0.0.0.0
      set_env API_SERVER_KEY "$API_SERVER_KEY"
    fi
    echo "API_SERVER_KEY=$API_SERVER_KEY"
    run_gateway --force-recreate
    ;;
  db-delete-journal)
    docker stop "$NAME" >/dev/null 2>&1 || true
    ensure_data_dir
    compose run --rm -T "$SERVICE" \
      python3 -c "import sqlite3; print(sqlite3.connect('/opt/data/state.db').execute('PRAGMA journal_mode=DELETE').fetchone()[0])"
    ;;
  volume-create)
    docker volume create "$VOLUME_NAME"
    ;;
  start-volume)
    USE_VOLUME=1
    run_gateway
    ;;
  setup-volume)
    USE_VOLUME=1
    one_shot setup
    ;;
  stop)
    if legacy_container; then
      docker stop "$NAME"
    else
      compose stop "$SERVICE"
    fi
    ;;
  restart)
    if legacy_container; then
      docker restart "$NAME"
    else
      compose restart "$SERVICE"
    fi
    ;;
  rm)
    if legacy_container; then
      docker rm -f "$NAME"
    else
      compose rm -sf "$SERVICE"
    fi
    ;;
  rmi)
    docker rmi "$IMAGE"
    ;;
  data-wipe)
    rm -rf "$DATA"
    mkdir -p "$DATA"
    echo "Reset Hermes data directory: $DATA"
    ;;
  stats)
    docker stats "$NAME"
    ;;
  image-version)
    docker run --rm "$IMAGE" --version
    ;;
  *)
    echo "Unknown Hermes command: ${cmd:-<empty>}" >&2
    echo "Usage: scripts/hermes.sh <command>" >&2
    exit 1
    ;;
esac
