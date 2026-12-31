#!/bin/sh
# Give a Hermes service git access through a GitHub App. See docs/Hermes Agent/Github.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
HELPER="$ROOT/scripts/git-credential-hermes-app.py"

# Paths inside the container. Hermes terminal commands use GIT_HOME as HOME.
APP_DIR=/opt/data/github-app
APP_HELPER="$APP_DIR/git-credential-hermes-app"
GIT_HOME=/opt/data/home
CREDENTIAL_KEY=credential.https://github.com.helper

die() {
  echo "$1" >&2
  exit 1
}

cmd="${1:-}"
shift || true
if [ "${1:-}" = "--" ]; then
  shift
fi
SERVICE="${1:-}"
[ -n "$SERVICE" ] || die "Usage: scripts/hermes-github.sh <key|connect|check|disconnect> <service> [args]"
shift

NAME=$(docker compose -f "$COMPOSE_FILE" config --format json | python3 -c '
import json, sys
svc = json.load(sys.stdin)["services"].get(sys.argv[1]) or {}
print(svc.get("container_name", ""))
' "$SERVICE")
[ -n "$NAME" ] || die "No '$SERVICE' service with a container_name in docker/hermes/docker-compose.yml."
docker ps --format '{{.Names}}' | grep -qx -- "$NAME" || die "Container $NAME is not running."

in_container() {
  docker exec -u hermes -e HOME="$GIT_HOME" "$NAME" "$@"
}

# Write stdin to a file in APP_DIR without exposing it to other users.
put() {
  docker exec -i -u hermes "$NAME" sh -c '
    set -eu
    umask 077
    mkdir -p "$1"
    cat >"$1/$2.tmp"
    chmod "$3" "$1/$2.tmp"
    mv "$1/$2.tmp" "$1/$2"
  ' sh "$APP_DIR" "$1" "$2"
}

case "$cmd" in
  key)
    pem="${1:-}"
    [ -n "$pem" ] || die "Usage: pnpm hermes:github:key $SERVICE <path/to/key.pem>"
    # pnpm runs scripts from the repo root, so resolve against the caller's directory.
    case "$pem" in
      /*) ;;
      *) pem="${INIT_CWD:-$PWD}/$pem" ;;
    esac
    [ -f "$pem" ] || die "No key file at $pem"
    grep -q 'PRIVATE KEY-----' "$pem" || die "$pem is not a PEM private key."
    put key.pem 600 <"$pem"
    echo "Copied the key to $NAME. Now delete $pem"
    ;;
  connect)
    app_id="${1:-}"
    installation_id="${2:-}"
    [ -n "$app_id" ] && [ -n "$installation_id" ] ||
      die "Usage: pnpm hermes:github:connect $SERVICE <app-id> <installation-id>"
    case "$app_id$installation_id" in
      *[!0-9]*) die "The App ID and Installation ID are both numbers." ;;
    esac
    in_container test -f "$APP_DIR/key.pem" ||
      die "$NAME has no key. Run: pnpm hermes:github:key $SERVICE <path/to/key.pem>"
    printf '{\n  "app_id": "%s",\n  "installation_id": "%s",\n  "key_path": "%s"\n}\n' \
      "$app_id" "$installation_id" "$APP_DIR/key.pem" | put app.json 600
    put git-credential-hermes-app 700 <"$HELPER"
    # Also proves that GitHub accepts the key and IDs before git is changed.
    identity=$(in_container "$APP_HELPER" identity) ||
      die "Could not connect $NAME to GitHub. Check the App ID, Installation ID, and key."
    bot_name=$(printf '%s\n' "$identity" | sed -n 1p)
    bot_email=$(printf '%s\n' "$identity" | sed -n 2p)
    in_container git config --global "$CREDENTIAL_KEY" "$APP_HELPER"
    in_container git config --global user.name "$bot_name"
    in_container git config --global user.email "$bot_email"
    echo "Connected $NAME to GitHub as $bot_name <$bot_email>"
    in_container "$APP_HELPER" check
    ;;
  check)
    in_container test -x "$APP_HELPER" ||
      die "$NAME is not connected. Run: pnpm hermes:github:connect $SERVICE <app-id> <installation-id>"
    in_container "$APP_HELPER" check
    ;;
  disconnect)
    for key in "$CREDENTIAL_KEY" user.name user.email; do
      # Exit code 5 means the setting was not there.
      in_container git config --global --unset-all "$key" || [ $? -eq 5 ] ||
        die "Could not remove $key from the git config in $NAME."
    done
    in_container rm -rf "$APP_DIR"
    echo "Removed the GitHub App key and git settings from $NAME. The key stays valid until you delete it on GitHub."
    ;;
  *)
    die "Unknown Hermes GitHub command: ${cmd:-<empty>}"
    ;;
esac
