#!/bin/sh
# Install a plugin from plugins/hermes into every Hermes service, or the ones named.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
HERMES_UID=$(id -u)
HERMES_GID=$(id -g)
export HERMES_UID HERMES_GID

die() {
  echo "$1" >&2
  exit 1
}

if [ "${1:-}" = "--" ]; then
  shift
fi
PLUGIN="${1:-}"
[ -n "$PLUGIN" ] || die "Usage: scripts/hermes-plugin.sh <plugin> [service...]"
shift

SOURCE="$ROOT/plugins/hermes/$PLUGIN"
[ -f "$SOURCE/plugin.yaml" ] || die "No plugin at plugins/hermes/$PLUGIN"

services=$(docker compose -f "$COMPOSE_FILE" config --format json | python3 -c '
import json, sys
wanted = sys.argv[1:]
services = json.load(sys.stdin)["services"]
for name in wanted:
    if name not in services:
        sys.exit(f"No {name} service in docker/hermes/docker-compose.yml")
for name, svc in services.items():
    if wanted and name not in wanted:
        continue
    data = next((v["source"] for v in svc.get("volumes", [])
                 if v["target"] == "/opt/data" and v["type"] == "bind"), "")
    if data and svc.get("container_name"):
        print(name, svc["container_name"], data, sep="\t")
' "$@")
[ -n "$services" ] || die "No Hermes services found."

tab=$(printf '\t')
echo "$services" | while IFS=$tab read -r SERVICE NAME DATA; do
  docker ps --format '{{.Names}}' | grep -qx -- "$NAME" || die "Container $NAME is not running."
  mkdir -p "$DATA/plugins/$PLUGIN"
  rsync -a --delete --exclude __pycache__ "$SOURCE/" "$DATA/plugins/$PLUGIN/"
  docker exec "$NAME" hermes plugins enable "$PLUGIN" --no-allow-tool-override </dev/null
  docker compose -f "$COMPOSE_FILE" restart "$SERVICE" </dev/null >/dev/null
  echo "Installed $PLUGIN on $NAME and restarted it."
done
