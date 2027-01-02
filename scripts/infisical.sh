#!/bin/sh
# Run Infisical and its Agent Vault proxy on the Mac. See docs/Hermes Agent/Agent Vault.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
COMPOSE_FILE="$ROOT/docker/infisical/docker-compose.yml"
# Outside this repo, because agents can read and change the repo.
# docker-compose.yml uses the same folder.
CONFIG="$HOME/.config/agent-vault"
BACKUPS="$HOME/agent-vault-backup"
URL=http://localhost:8085
LOCAL_DOMAIN=http://infisical:8080

die() {
  echo "$1" >&2
  exit 1
}

compose() {
  docker compose -f "$COMPOSE_FILE" "$@"
}

require_setup() {
  [ -f "$CONFIG/infisical.env" ] && [ -f "$CONFIG/db.env" ] ||
    die "Missing keys in $CONFIG. Run: pnpm infisical:setup"
}

# After a move to the cloud, only the proxy runs on the Mac.
uses_cloud() {
  [ -f "$CONFIG/proxy.env" ] && ! grep -qxF "INFISICAL_DOMAIN=$LOCAL_DOMAIN" "$CONFIG/proxy.env"
}

wait_ready() {
  echo "Waiting for Infisical. The first start takes a while."
  tries=0
  until curl -fsS -m 5 "$URL/api/status" >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 90 ] || die "Infisical did not become ready. Run: pnpm infisical:logs"
    sleep 2
  done
  echo "Infisical is ready at $URL"
}

copy_value() {
  require_setup
  value=$(sed -n "s/^$1=//p" "$CONFIG/infisical.env")
  [ -n "$value" ] || die "No $1 in $CONFIG/infisical.env"
  printf %s "$value" | pbcopy
  echo "Copied $1 to the clipboard."
}

cmd="${1:-}"
shift || true
if [ "${1:-}" = "--" ]; then
  shift
fi

case "$cmd" in
  setup)
    docker info >/dev/null 2>&1 || die "Docker is not running."
    for file in db.env infisical.env; do
      [ ! -e "$CONFIG/$file" ] || die "$CONFIG/$file already exists. Nothing was changed."
    done
    # New keys cannot open an existing database.
    if docker volume inspect agent-vault_pg_data >/dev/null 2>&1; then
      die "An Infisical database already exists, but its keys are not in $CONFIG. Restore db.env and infisical.env there."
    fi
    db_password=$(openssl rand -hex 32)
    encryption_key=$(openssl rand -base64 32)
    auth_secret=$(openssl rand -base64 32)
    setup_token=$(openssl rand -hex 16)
    umask 077
    mkdir -p "$CONFIG"
    chmod 700 "$CONFIG"
    cat >"$CONFIG/db.env" <<EOF
POSTGRES_USER=infisical
POSTGRES_DB=infisical
POSTGRES_PASSWORD=$db_password
EOF
    cat >"$CONFIG/infisical.env" <<EOF
ENCRYPTION_KEY=$encryption_key
AUTH_SECRET=$auth_secret
INSTANCE_SETUP_TOKEN=$setup_token
DB_CONNECTION_URI=postgres://infisical:$db_password@db:5432/infisical
REDIS_URL=redis://redis:6379
SITE_URL=$URL
TELEMETRY_ENABLED=false
EOF
    echo "Created the keys in $CONFIG"
    echo "Save the encryption key in your password manager now: pnpm infisical:key:copy"
    echo "Then run: pnpm infisical:start"
    ;;
  key-copy)
    copy_value ENCRYPTION_KEY
    ;;
  setup-token-copy)
    copy_value INSTANCE_SETUP_TOKEN
    ;;
  start)
    require_setup
    if uses_cloud; then
      compose up -d proxy
      echo "Started only the proxy, because it uses Infisical in the cloud."
    elif [ -f "$CONFIG/proxy.env" ]; then
      compose up -d
      wait_ready
    else
      compose up -d infisical
      wait_ready
      echo "The proxy is not connected yet. Create it in Infisical, then run: pnpm infisical:proxy:connect"
    fi
    ;;
  proxy-connect)
    require_setup
    domain="${1:-$LOCAL_DOMAIN}"
    case "$domain" in
      "$LOCAL_DOMAIN" | https://*) ;;
      *) die "Usage: pnpm infisical:proxy:connect [https://app.infisical.com]" ;;
    esac
    [ -t 0 ] || die "Run this in a terminal, so you can paste the token."
    trap 'stty echo' EXIT
    trap 'exit 1' HUP INT TERM
    printf 'Proxy token: '
    stty -echo
    IFS= read -r token
    stty echo
    echo
    case "$token" in
      "" | *[[:space:]]*) die "The token is empty or contains a space. Nothing was changed." ;;
    esac
    (
      umask 077
      printf 'INFISICAL_DOMAIN=%s\nINFISICAL_AGENT_VAULT_PROXY_TOKEN=%s\n' "$domain" "$token" >"$CONFIG/proxy.env.tmp"
      mv "$CONFIG/proxy.env.tmp" "$CONFIG/proxy.env"
    )
    if [ "$domain" = "$LOCAL_DOMAIN" ]; then
      compose up -d infisical
      wait_ready
    fi
    compose up -d --no-deps --force-recreate proxy
    echo "Started the proxy. Check that Infisical shows it as Healthy, or run: pnpm infisical:proxy:logs"
    ;;
  stop)
    require_setup
    compose stop
    ;;
  restart)
    require_setup
    compose restart
    ;;
  ps)
    require_setup
    compose ps -a
    ;;
  status)
    curl -fsS -m 5 "$URL/api/status" || die "Infisical does not answer at $URL. Run: pnpm infisical:ps"
    echo
    ;;
  open)
    open "$URL"
    ;;
  logs)
    docker logs --tail 50 agent-vault-infisical
    ;;
  logs-follow)
    docker logs --tail 50 -f agent-vault-infisical
    ;;
  proxy-logs)
    docker logs --tail 50 agent-vault-proxy
    ;;
  proxy-logs-follow)
    docker logs --tail 50 -f agent-vault-proxy
    ;;
  backup)
    umask 077
    mkdir -p "$BACKUPS"
    chmod 700 "$BACKUPS"
    file="$BACKUPS/infisical-$(date +%Y-%m-%d-%H%M%S).dump"
    docker exec agent-vault-db pg_dump -U infisical -Fc infisical >"$file.tmp" || {
      rm -f "$file.tmp"
      die "The backup failed. Is the database running? Check: pnpm infisical:ps"
    }
    mv "$file.tmp" "$file"
    echo "Saved $file"
    echo "It is useless without ENCRYPTION_KEY. Keep that somewhere else, such as your password manager."
    ;;
  *)
    die "Unknown Infisical command: ${cmd:-<empty>}"
    ;;
esac
