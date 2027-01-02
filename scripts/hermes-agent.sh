#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

IMAGE="${HERMES_IMAGE:-nousresearch/hermes-agent:latest}"
SOURCE_NAME="${HERMES_CONTAINER:-hermes}"
SOURCE_DATA="${HERMES_DATA_DIR:-$HOME/Projects/AI/.hermes}"
SOURCE_DATA="${SOURCE_DATA%/}"
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"

HERMES_UID=$(id -u)
HERMES_GID=$(id -g)
export HERMES_IMAGE="$IMAGE" HERMES_CONTAINER="$SOURCE_NAME" HERMES_DATA_DIR="$SOURCE_DATA"
export HERMES_UID HERMES_GID

compose() {
  docker compose -f "$COMPOSE_FILE" "$@"
}

die() {
  echo "$1" >&2
  exit 1
}

cmd="${1:-}"
shift || true
if [ "${1:-}" = "--" ]; then
  shift
fi

# List every agent defined in Compose. This is the only command without a name.
if [ "$cmd" = list ]; then
  config=$(compose config --format json) || die "Could not read docker/hermes/docker-compose.yml."
  states=$(docker ps -a --format '{{.Names}}={{.State}}') || die "Could not list Docker containers."
  printf '%s' "$config" | python3 -c '
import json, sys
states = dict(line.split("=", 1) for line in sys.argv[1].splitlines())
rows = [("AGENT", "CONTAINER", "STATE", "API", "WEB UI", "DATA")]
for name, svc in json.load(sys.stdin)["services"].items():
    container = svc.get("container_name", "-")
    ports = {p["target"]: str(p.get("published", "-")) for p in svc.get("ports", [])}
    data = next((v["source"] for v in svc.get("volumes", []) if v["target"] == "/opt/data"), "-")
    rows.append((name, container, states.get(container, "not created"),
                 ports.get(8642, "-"), ports.get(9120, "-"), data))
widths = [max(map(len, col)) for col in zip(*rows)]
for row in rows:
    print("  ".join(cell.ljust(width) for cell, width in zip(row, widths)).rstrip())
' "$states"
  exit
fi

AGENT="${1:-}"
[ -n "$AGENT" ] || die "Usage: scripts/hermes-agent.sh <command> <name> [args]"
shift
if [ "${1:-}" = "--" ]; then
  shift
fi

case "$AGENT" in
  default) die "'default' is reserved. Use 'hermes' for the original install." ;;
  [!a-z0-9]* | *[!a-z0-9_-]*) die "Agent names use lowercase letters, digits, '-' and '_'." ;;
esac
[ "${#AGENT}" -le 64 ] || die "Agent names are at most 64 characters."

# The original install may use a named volume or a container from before Compose.
# hermes.sh handles both, so it owns the commands that depend on them.
if [ "$AGENT" = hermes ]; then
  case "$cmd" in
    create | move | delete-profile | docs-copy)
      die "'$cmd' does not apply to 'hermes', the original install. Pass an isolated agent's name." ;;
    start | upgrade | stop | restart | rm) exec sh "$ROOT/scripts/hermes.sh" "$cmd" ;;
    api) exec sh "$ROOT/scripts/hermes.sh" api-start ;;
  esac
fi

PROFILE="$SOURCE_DATA/profiles/$AGENT"

# Read this agent's container name, data directory, and ports from Compose.
settings=$(compose config --format json | python3 -c '
import json, sys
name = sys.argv[1]
services = json.load(sys.stdin)["services"]
svc = services.get(name)
if svc is None:
    sys.exit(3)
def data(s):
    return next((v["source"] for v in s.get("volumes", []) if v["target"] == "/opt/data" and v["type"] == "bind"), "")
def port(target):
    return next((str(p.get("published", "")) for p in svc.get("ports", []) if p["target"] == target), "-")
path = data(svc)
if not path or not svc.get("container_name"):
    sys.exit(4)
for other, o in services.items():
    if other != name and (data(o) == path or o.get("container_name") == svc["container_name"]
                          or set(o.get("networks", {})) & set(svc.get("networks", {}))):
        sys.exit(5)
print(svc["container_name"], port(8642), port(9120), path, sep="\t")
' "$AGENT") || {
  case $? in
    3) die "No '$AGENT' service in docker/hermes/docker-compose.yml. Add one first (see docs/Hermes Agent/Docker.md)." ;;
    4) die "Service '$AGENT' needs a container_name and a bind mount at /opt/data." ;;
    5) die "Service '$AGENT' shares a container name, data directory, or network with another service." ;;
    *) die "Could not read docker/hermes/docker-compose.yml." ;;
  esac
}
tab=$(printf '\t')
IFS=$tab read -r NAME API_PORT WEBAPP_PORT DATA <<EOF
$settings
EOF

is_running() {
  docker ps --format '{{.Names}}' | grep -qx -- "$1"
}

exists() {
  docker ps -a --format '{{.Names}}' | grep -qx -- "$1"
}

require_running() {
  is_running "$1" || die "Container $1 is not running."
}

require_data() {
  [ -d "$DATA" ] || die "Missing $DATA. Run: pnpm hermes:agent:move $AGENT"
}

create_data() {
  [ ! -e "$DATA" ] || die "$DATA already exists."
  mkdir -m 700 "$DATA"
}

# Run hermes in a container, attaching a TTY when one is available.
hermes_in() {
  container=$1
  shift
  require_running "$container"
  if [ -t 0 ] && [ -t 1 ]; then
    docker exec -it "$container" hermes "$@"
  else
    docker exec "$container" hermes "$@"
  fi
}

hermes_quiet() {
  require_running "$NAME"
  docker exec "$NAME" hermes "$@"
}

restart_agent() {
  compose restart "$AGENT" >/dev/null
  tries=0
  until docker exec "$NAME" hermes --version >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 30 ] || die "$NAME did not come back after restarting."
    sleep 1
  done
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

case "$cmd" in
  create)
    auth=--isolated-auth
    for arg in "$@"; do
      case "$arg" in
        --no-credentials | --isolated-auth) auth= ;;
      esac
    done
    # shellcheck disable=SC2086
    hermes_in "$SOURCE_NAME" profile create "$AGENT" $auth --no-alias "$@"
    ;;
  move)
    [ -d "$PROFILE" ] || die "Missing profile $PROFILE. Run: pnpm hermes:agent:create $AGENT"
    create_data
    restart_source=0
    copied=0
    cleanup() {
      [ "$copied" = 1 ] || rm -rf "$DATA"
      [ "$restart_source" = 0 ] || docker start "$SOURCE_NAME" >/dev/null
    }
    trap cleanup EXIT
    trap 'exit 130' INT TERM
    if is_running "$SOURCE_NAME"; then
      restart_source=1
      docker stop "$SOURCE_NAME" >/dev/null
    fi
    rsync -a \
      --exclude '/gateway.lock' --exclude '/gateway.pid' --exclude '/gateway.sock' \
      --exclude '/gateway_state.json' --exclude '/runtime/' --exclude '/cache/' \
      "$PROFILE/" "$DATA/"
    chmod 700 "$DATA"
    copied=1
    echo "Copied $PROFILE to $DATA"
    ;;
  setup)
    [ -d "$DATA" ] || create_data
    if exists "$NAME"; then
      hermes_in "$NAME" setup
    else
      compose run --rm "$AGENT" setup
    fi
    ;;
  start)
    require_data
    compose up -d "$AGENT"
    echo "Started $NAME (API port $API_PORT, Web UI port $WEBAPP_PORT)"
    ;;
  upgrade)
    require_data
    compose pull "$AGENT"
    compose up -d --force-recreate "$AGENT"
    ;;
  stop)
    compose stop "$AGENT"
    ;;
  restart)
    compose restart "$AGENT"
    ;;
  rm)
    compose rm -sf "$AGENT"
    echo "Removed $NAME. Data remains in $DATA"
    ;;
  ps)
    compose ps -a "$AGENT"
    ;;
  logs)
    compose logs --tail 50 "$AGENT"
    ;;
  status)
    hermes_quiet status --full
    ;;
  doctor)
    hermes_in "$NAME" doctor
    ;;
  cli)
    hermes_in "$NAME" "$@"
    ;;
  cursor-plugin)
    hermes_in "$NAME" plugins install cursor-provider
    restart_agent
    hermes_quiet doctor
    ;;
  cursor-auth)
    hermes_in "$NAME" auth add cursor
    ;;
  model)
    hermes_in "$NAME" model
    ;;
  fallback-add | fallback-list | fallback-check | fallback-remove | fallback-clear)
    action=${cmd#fallback-}
    usage="Usage: pnpm hermes:agent:fallback:$action <name> [-p <profile>]"
    [ "$action" != check ] || usage="$usage [--live]"
    profile=
    live=
    while [ "$#" -gt 0 ]; do
      case "$1" in
        -p | --profile)
          case "${2:-}" in
            "" | -*) die "$usage" ;;
          esac
          profile=$2
          shift 2
          ;;
        --live)
          [ "$action" = check ] || die "$usage"
          live=--live
          shift
          ;;
        *) die "$usage" ;;
      esac
    done
    set -- fallback "$action"
    [ -z "$live" ] || set -- "$@" "$live"
    [ -z "$profile" ] || set -- -p "$profile" "$@"
    hermes_in "$NAME" "$@"
    case "$action" in
      add | remove | clear)
        echo "If you changed the fallback list, restart the agent: pnpm hermes:agent:restart $AGENT"
        ;;
    esac
    ;;
  skills)
    usage="Usage: pnpm hermes:agent:skills <name> [-p <profile>]"
    case "$#:${1:-}" in
      0:) ;;
      2:-p | 2:--profile)
        case "$2" in
          "" | -*) die "$usage" ;;
        esac
        ;;
      *) die "$usage" ;;
    esac
    hermes_in "$NAME" "$@" skills config
    echo "If you changed any skills, a restart is needed: pnpm hermes:agent:restart $AGENT"
    ;;
  docs-copy)
    require_data
    [ -d "$SOURCE_DATA/hermes-docs-mcp" ] || die "Missing $SOURCE_DATA/hermes-docs-mcp"
    rsync -a "$SOURCE_DATA/hermes-docs-mcp/" "$DATA/hermes-docs-mcp/"
    echo "Copied hermes-docs-mcp to $DATA"
    ;;
  docs-remove)
    hermes_in "$NAME" mcp remove hermes-docs
    ;;
  webapp)
    require_running "$NAME"
    port=$WEBAPP_PORT
    [ "$port" != - ] || die "$NAME does not publish port 9120."
    hermes_quiet config set webapp.enabled true
    hermes_quiet config set webapp.host 0.0.0.0
    hermes_quiet config set webapp.port 9120
    hermes_quiet config set webapp.public_url "http://localhost:$port"
    hermes_in "$NAME" webapp password --username "${HERMES_WEBAPP_USER:-admin}"
    restart_agent
    echo "Web UI enabled at http://localhost:$port"
    ;;
  api)
    require_data
    require_running "$NAME"
    [ "$API_PORT" != - ] || die "$NAME does not publish port 8642."
    key="${API_SERVER_KEY:-$(openssl rand -hex 32)}"
    [ "${#key}" -ge 8 ] || die "API_SERVER_KEY must be at least 8 characters."
    set_env API_SERVER_ENABLED true
    set_env API_SERVER_HOST 0.0.0.0
    set_env API_SERVER_KEY "$key"
    restart_agent
    echo "API server enabled at http://localhost:$API_PORT"
    echo "API_SERVER_KEY=$key"
    ;;
  slack-manifest)
    hermes_quiet slack manifest --agent-view --write
    ;;
  delete-profile)
    require_data
    hermes_in "$SOURCE_NAME" profile delete "$AGENT"
    ;;
  *)
    die "Unknown Hermes agent command: ${cmd:-<empty>}"
    ;;
esac
