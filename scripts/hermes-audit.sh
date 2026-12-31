#!/bin/sh
# Audit what a Hermes profile did. Read-only. See docs/Hermes Agent/Audit.md.
set -eu
umask 077

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
AUDITOR="$ROOT/scripts/hermes-audit.py"
CONTAINER_PYTHON=/opt/hermes/.venv/bin/python3

die() {
  echo "$1" >&2
  exit 1
}

usage() {
  die "Usage: pnpm hermes:audit <agent> [-p profile] [--since 'YYYY-MM-DD HH:MM'] [--until 'YYYY-MM-DD HH:MM'] [--out folder]"
}

AGENT=""
PROFILE=default
SINCE=""
UNTIL=""
OUT="$HOME/hermes-audit"
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; continue ;;
    -p | --since | --until | --out)
      [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value."
      case "$1" in
        -p) PROFILE=$2 ;;
        --since) SINCE=$2 ;;
        --until) UNTIL=$2 ;;
        --out) OUT=$2 ;;
      esac
      shift 2
      ;;
    -*) die "Unknown option: $1" ;;
    *)
      [ -z "$AGENT" ] || die "Unexpected argument: $1"
      AGENT=$1
      shift
      ;;
  esac
done
[ -n "$AGENT" ] || usage

for name in "$AGENT" "$PROFILE"; do
  case "$name" in
    [!a-z0-9]* | *[!a-z0-9_-]*) die "Names use lowercase letters, digits, '-' and '_'." ;;
  esac
done
[ "$AGENT" != default ] || die "'default' is reserved. Use 'hermes' for the original install."
case "$OUT" in
  /*) ;;
  *) OUT="${INIT_CWD:-$PWD}/$OUT" ;;
esac

range=$(python3 "$AUDITOR" range "$SINCE" "$UNTIL") || exit 1
command -v docker >/dev/null 2>&1 || die "docker is required."

config=$(docker compose -f "$COMPOSE_FILE" config --format json) ||
  die "Could not read docker/hermes/docker-compose.yml."
settings=$(printf '%s' "$config" | python3 -c '
import json, os, sys
services = json.load(sys.stdin)["services"]
name = (services.get(sys.argv[1]) or {}).get("container_name")
if not name:
    sys.exit("No service named %s with a container_name in docker/hermes/docker-compose.yml. To list agents, run: pnpm hermes:agent:list" % sys.argv[1])
# An agent must not be able to read or change the report.
out = os.path.realpath(sys.argv[2])
folders = [sys.argv[3]] + [v["source"] for s in services.values() for v in s.get("volumes", []) if v.get("type") == "bind"]
path = out
while True:
    for folder in folders:
        if os.path.exists(path) and os.path.exists(folder) and os.path.samefile(path, folder):
            sys.exit("%s is inside %s, which an agent can see. Choose another folder." % (out, folder))
    if path == os.path.dirname(path):
        break
    path = os.path.dirname(path)
print(name)
' "$AGENT" "$OUT" "$ROOT") || exit 1
NAME=$settings

docker ps --format '{{.Names}}' | grep -qx -- "$NAME" ||
  die "Container $NAME is not running. Start it with: pnpm hermes:agent:start $AGENT"

mkdir -p "$OUT"
DIR=$(mktemp -d "$OUT/$AGENT-$PROFILE-$(date +%Y%m%d-%H%M%S).XXXX") || die "Could not write to $OUT."
done=0
trap '[ "$done" = 1 ] || rm -rf "$DIR"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Auditing $PROFILE in $NAME. This can take a few minutes."
# The script runs from stdin, so nothing is installed in the container. Secrets are
# compared there, and only masked results come back.
# shellcheck disable=SC2086
docker exec -i -u hermes "$NAME" "$CONTAINER_PYTHON" -I - collect "$PROFILE" $range <"$AUDITOR" >"$DIR/result.json" ||
  die "The audit did not finish, so there is no report."
python3 "$AUDITOR" write "$DIR" || die "The audit result could not be read, so there is no report."
rm -f "$DIR/result.json"
done=1
echo
echo "Full report: $DIR/report.txt"
echo "Every tool call: $DIR/calls.txt"
