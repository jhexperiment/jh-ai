#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

IMAGE="${HERMES_IMAGE:-nousresearch/hermes-agent:latest}"
NAME="${HERMES_CONTAINER:-hermes}"
DATA="${HERMES_DATA_DIR:-$HOME/Projects/AI/.hermes}"
VOLUME_NAME="${HERMES_VOLUME:-hermes-data}"
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"

ensure_data_dir() {
  mkdir -p "$DATA"
}

data_mount() {
  printf '%s' "$DATA:/opt/data"
}

uid_gid_flags() {
  printf '%s' "-e HERMES_UID=$(id -u) -e HERMES_GID=$(id -g)"
}

remove_container() {
  docker rm -f "$NAME" >/dev/null 2>&1 || true
}

container_running() {
  docker ps --format '{{.Names}}' | grep -qx "$NAME"
}

container_exists() {
  docker ps -a --format '{{.Names}}' | grep -qx "$NAME"
}

run_hermes() {
  if container_running; then
    docker exec -it "$NAME" hermes "$@"
  else
    ensure_data_dir
    docker run -it --rm -v "$(data_mount)" "$IMAGE" "$@"
  fi
}

run_hermes_nontty() {
  if container_running; then
    docker exec "$NAME" hermes "$@"
  else
    ensure_data_dir
    docker run --rm -v "$(data_mount)" "$IMAGE" "$@"
  fi
}

run_hermes_stdin() {
  if container_running; then
    docker exec -i "$NAME" hermes "$@"
  else
    ensure_data_dir
    docker run -i --rm -v "$(data_mount)" "$IMAGE" "$@"
  fi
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
  # shellcheck disable=SC2046
  docker run -d \
    --name "$NAME" \
    --restart unless-stopped \
    --shm-size=1g \
    $(uid_gid_flags) \
    -v "$(data_mount)" \
    "$@" \
    "$IMAGE" gateway run
}

cmd="${1:-}"
shift || true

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
    docker pull "$IMAGE"
    ;;
  setup)
    ensure_data_dir
    docker run -it --rm -v "$(data_mount)" "$IMAGE" setup
    ;;
  setup-portal)
    ensure_data_dir
    docker run -it --rm -v "$(data_mount)" "$IMAGE" setup --portal
    ;;
  gateway-setup)
    ensure_data_dir
    docker run -it --rm -v "$(data_mount)" "$IMAGE" gateway setup
    ;;
  start)
    if container_exists; then
      docker start "$NAME"
    else
      run_gateway -p 8642:8642
    fi
    ;;
  ps)
    docker ps --filter "name=$NAME"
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
    ensure_data_dir
    docker run -it --rm -v "$(data_mount)" "$IMAGE"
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
    ensure_data_dir
    HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f "$COMPOSE_FILE" up -d
    ;;
  compose-logs)
    docker compose -f "$COMPOSE_FILE" logs -f
    ;;
  compose-pull)
    docker compose -f "$COMPOSE_FILE" pull
    ;;
  compose-upgrade)
    docker compose -f "$COMPOSE_FILE" pull
    HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f "$COMPOSE_FILE" up -d
    ;;
  webapp-enable)
    ensure_data_dir
    run_hermes_nontty config set webapp.enabled true
    run_hermes_nontty config set webapp.host 0.0.0.0
    run_hermes_nontty config set webapp.port 9120
    run_hermes_nontty config set webapp.public_url "http://localhost:9120"
    remove_container
    run_gateway -p 8642:8642 -p 127.0.0.1:9120:9120
    echo "Webapp enabled at http://localhost:9120"
    ;;
  webapp-start)
    remove_container
    run_gateway -p 8642:8642 -p 127.0.0.1:9120:9120
    ;;
  webapp-password)
    username="${HERMES_WEBAPP_USER:-admin}"
    if container_running; then
      docker exec -it "$NAME" hermes webapp password --username "$username"
      remove_container
      run_gateway -p 8642:8642 -p 127.0.0.1:9120:9120
      echo "Webapp password set. Open http://localhost:9120 and sign in as $username"
    else
      ensure_data_dir
      docker run -it --rm -v "$(data_mount)" "$IMAGE" webapp password --username "$username"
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
    remove_container
    API_SERVER_KEY="${API_SERVER_KEY:-$(openssl rand -hex 32)}"
    echo "API_SERVER_KEY=$API_SERVER_KEY"
    run_gateway \
      -p 127.0.0.1:8642:8642 \
      -e API_SERVER_ENABLED=true \
      -e API_SERVER_HOST=0.0.0.0 \
      -e "API_SERVER_KEY=$API_SERVER_KEY"
    ;;
  db-delete-journal)
    docker stop "$NAME" >/dev/null 2>&1 || true
    docker run --rm \
      -v "$(data_mount)" \
      "$IMAGE" \
      python3 -c "import sqlite3; print(sqlite3.connect('/opt/data/state.db').execute('PRAGMA journal_mode=DELETE').fetchone()[0])"
    ;;
  volume-create)
    docker volume create "$VOLUME_NAME"
    ;;
  start-volume)
    docker run -d \
      --name "$NAME" \
      --restart unless-stopped \
      --shm-size=1g \
      -v "$VOLUME_NAME:/opt/data" \
      -p 8642:8642 \
      "$IMAGE" gateway run
    ;;
  setup-volume)
    docker run -it --rm -v "$VOLUME_NAME:/opt/data" "$IMAGE" setup
    ;;
  upgrade)
    docker pull "$IMAGE"
    remove_container
    run_gateway -p 8642:8642
    ;;
  stop)
    docker stop "$NAME"
    ;;
  restart)
    docker restart "$NAME"
    ;;
  rm)
    docker rm -f "$NAME"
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
