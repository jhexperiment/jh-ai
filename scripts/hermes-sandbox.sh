#!/bin/sh
# Run a Hermes agent's shell in an OrbStack sandbox. See docs/Hermes Agent/Installation.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
SANDBOX_USER=agent
SANDBOX_HOME=/home/agent

HERMES_UID=$(id -u)
HERMES_GID=$(id -g)
export HERMES_UID HERMES_GID

die() {
  echo "$1" >&2
  exit 1
}

usage() {
  die "Usage: scripts/hermes-sandbox.sh <command> <agent> [-p profile] [--shared] [--no-mount] [--force]"
}

cmd="${1:-}"
shift || true
if [ "${1:-}" = "--" ]; then
  shift
fi

AGENT=""
PROFILE=""
SHARED=0
NO_MOUNT=0
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift ;;
    -p)
      [ $# -ge 2 ] || die "-p needs a profile name."
      PROFILE=$2
      shift 2
      ;;
    --shared) SHARED=1; shift ;;
    --no-mount) NO_MOUNT=1; shift ;;
    --force) FORCE=1; shift ;;
    -*) die "Unknown option: $1" ;;
    *)
      [ -z "$AGENT" ] || die "Unexpected argument: $1"
      AGENT=$1
      shift
      ;;
  esac
done

[ -n "$cmd" ] || usage
[ -n "$AGENT" ] || usage

valid_name() {
  case "$1" in
    default) die "'default' is reserved. Use 'hermes' for the original install." ;;
    [!a-z0-9]* | *[!a-z0-9_-]*) die "Names use lowercase letters, digits, '-' and '_'." ;;
  esac
  [ "${#1}" -le 64 ] || die "Names are at most 64 characters."
}

valid_name "$AGENT"
if [ -n "$PROFILE" ]; then
  valid_name "$PROFILE"
fi
if [ "$SHARED" = 1 ] && [ -z "$PROFILE" ]; then
  die "--shared needs -p <profile>."
fi

command -v orb >/dev/null 2>&1 || die "OrbStack is required. Install it, then retry."

# Read this agent's container name and workspace mounts from Compose.
settings=$(docker compose -f "$COMPOSE_FILE" config --format json | python3 -c '
import json, sys
name = sys.argv[1]
services = json.load(sys.stdin)["services"]
svc = services.get(name)
if svc is None:
    sys.exit(3)
container = svc.get("container_name") or ""
if not container:
    sys.exit(4)
write_root = (svc.get("environment") or {}).get("HERMES_WRITE_SAFE_ROOT") or ""
print(container)
print(write_root)
for vol in svc.get("volumes", []):
    target = vol.get("target") or ""
    source = vol.get("source") or ""
    if vol.get("type") == "bind" and target != "/opt/data" and source and target:
        print(source + "\t" + target)
' "$AGENT") || {
  case $? in
    3) die "No '$AGENT' service in docker/hermes/docker-compose.yml. Add one first (see docs/Hermes Agent/Agents.md)." ;;
    4) die "Service '$AGENT' needs a container_name." ;;
    *) die "Could not read docker/hermes/docker-compose.yml." ;;
  esac
}

CONTAINER=$(printf '%s\n' "$settings" | sed -n 1p)
WRITE_ROOT=$(printf '%s\n' "$settings" | sed -n 2p)
MOUNTS=$(printf '%s\n' "$settings" | sed -n '3,$p')

# Dedicated profile sandboxes stay separate from the agent sandbox.
if [ -n "$PROFILE" ] && [ "$SHARED" = 0 ]; then
  SANDBOX="hermes-sandbox-$PROFILE"
  SANDBOX_KEY="/opt/data/sandbox_key_$(printf '%s' "$PROFILE" | tr '-' '_')"
  AUTO_MOUNT=0
elif [ "$AGENT" = hermes ]; then
  SANDBOX=hermes-sandbox
  SANDBOX_KEY=/opt/data/sandbox_key
  AUTO_MOUNT=1
else
  SANDBOX="hermes-sandbox-$AGENT"
  SANDBOX_KEY=/opt/data/sandbox_key
  AUTO_MOUNT=1
fi
if [ "$NO_MOUNT" = 1 ]; then
  AUTO_MOUNT=0
fi

require_running() {
  docker ps --format '{{.Names}}' | grep -qx -- "$CONTAINER" || die "Container $CONTAINER is not running."
}

machine_exists() {
  orb list -q | grep -qx -- "$SANDBOX"
}

machine_running() {
  orb list -q -r | grep -qx -- "$SANDBOX"
}

require_machine() {
  machine_exists || die "Sandbox $SANDBOX does not exist. Run: pnpm hermes:sandbox:create $AGENT${PROFILE:+ -p $PROFILE}"
  machine_running || orb start "$SANDBOX" >/dev/null
}

wait_machine() {
  tries=0
  until orb -m "$SANDBOX" -u root true >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || die "Sandbox $SANDBOX did not become ready."
    sleep 1
  done
}

hermes_cli() {
  require_running
  if [ -n "$PROFILE" ]; then
    if [ -t 0 ] && [ -t 1 ]; then
      docker exec -it "$CONTAINER" hermes -p "$PROFILE" "$@"
    else
      docker exec "$CONTAINER" hermes -p "$PROFILE" "$@"
    fi
  elif [ -t 0 ] && [ -t 1 ]; then
    docker exec -it "$CONTAINER" hermes "$@"
  else
    docker exec "$CONTAINER" hermes "$@"
  fi
}

public_key() {
  require_running
  docker exec -u hermes "$CONTAINER" cat "$SANDBOX_KEY.pub"
}

ssh_sandbox() {
  require_running
  docker exec -u hermes "$CONTAINER" ssh -i "$SANDBOX_KEY" \
    -o StrictHostKeyChecking=accept-new \
    -o BatchMode=yes \
    "$SANDBOX_USER@$SANDBOX.orb.local" "$@"
}

orb_mounts_value() {
  if [ "$AUTO_MOUNT" != 1 ] || [ -z "$MOUNTS" ]; then
    return
  fi
  printf '%s\n' "$MOUNTS" | python3 -c '
import sys
parts = []
for line in sys.stdin:
    line = line.rstrip("\n")
    if not line:
        continue
    source, target = line.split("\t", 1)
    parts.append(source + ":" + target)
print(",".join(parts))
'
}

ensure_write_root() {
  [ -n "$WRITE_ROOT" ] || return 0
  case ":$WRITE_ROOT:" in
    *:"$SANDBOX_HOME":*) return 0 ;;
  esac
  python3 - "$COMPOSE_FILE" "$AGENT" "$SANDBOX_HOME" <<'PY'
import pathlib, sys
path, service, home = sys.argv[1], sys.argv[2], sys.argv[3]
file = pathlib.Path(path)
lines = file.read_text().splitlines(True)
in_services = False
in_service = False
changed = False
found = False
out = []
for line in lines:
    stripped = line.lstrip(" ")
    indent = len(line) - len(stripped)
    if line.startswith("services:"):
        in_services = True
        in_service = False
        out.append(line)
        continue
    if in_services and indent == 0 and stripped.strip() and not stripped.startswith("#"):
        in_services = False
        in_service = False
    if in_services and indent == 2 and stripped.endswith(":\n"):
        in_service = stripped[:-2] == service
    if in_service and "HERMES_WRITE_SAFE_ROOT:" in line:
        found = True
        prefix, value = line.split("HERMES_WRITE_SAFE_ROOT:", 1)
        current = value.strip()
        parts = [part for part in current.split(":") if part]
        if home not in parts:
            parts.append(home)
            newline = "\n" if line.endswith("\n") else ""
            line = f"{prefix}HERMES_WRITE_SAFE_ROOT: {':'.join(parts)}{newline}"
            changed = True
    out.append(line)
if not found:
    sys.exit(f"Service '{service}' has no HERMES_WRITE_SAFE_ROOT in docker/hermes/docker-compose.yml.")
if changed:
    file.write_text("".join(out))
    print(f"Updated HERMES_WRITE_SAFE_ROOT for {service} to include {home}")
else:
    print(f"HERMES_WRITE_SAFE_ROOT for {service} already includes {home}")
PY
}

connection_ok() {
  output=$(ssh_sandbox 'hostname; whoami') || return 1
  host=$(printf '%s\n' "$output" | sed -n 1p)
  user=$(printf '%s\n' "$output" | sed -n 2p)
  [ "$host" = "$SANDBOX" ] && [ "$user" = "$SANDBOX_USER" ]
}

write_checks() {
  mounts=$(orb config get "machine.$SANDBOX.mounts" 2>/dev/null || true)
  [ -n "$mounts" ] || return 0
  oldifs=$IFS
  IFS=,
  for mount in $mounts; do
    dest=${mount#*:}
    [ "$dest" != "$mount" ] || dest=$mount
    ssh_sandbox "f='$dest/.sandbox-test'; touch \"\$f\" && rm \"\$f\" && echo writable" | grep -qx writable ||
      die "Sandbox user cannot write to $dest. See Give the sandbox a project in docs/Hermes Agent/Installation.md."
    echo "writable $dest"
  done
  IFS=$oldifs
}

case "$cmd" in
  create)
    if [ "$SHARED" = 1 ]; then
      die "Create the agent sandbox instead: pnpm hermes:sandbox:create $AGENT"
    fi
    orb config set machines.expose_ports_to_lan false >/dev/null
    if machine_exists; then
      require_machine
      echo "Sandbox $SANDBOX already exists."
    else
      set -- orb create --isolated --isolate-network
      if [ "$AUTO_MOUNT" = 1 ] && [ -n "$MOUNTS" ]; then
        while IFS=$(printf '\t') read -r source target; do
          [ -n "$source" ] || continue
          [ -d "$source" ] || die "Missing project directory $source"
          set -- "$@" --mount "$source:$target"
        done <<EOF
$MOUNTS
EOF
      fi
      set -- "$@" ubuntu "$SANDBOX"
      "$@"
      wait_machine
      echo "Created sandbox $SANDBOX"
    fi
    echo "OrbStack machine ports stay private (machines.expose_ports_to_lan=false)."
    ;;
  key)
    require_running
    if docker exec -u hermes "$CONTAINER" test -f "$SANDBOX_KEY"; then
      echo "Reusing $SANDBOX_KEY in $CONTAINER"
    else
      docker exec -u hermes "$CONTAINER" ssh-keygen -t ed25519 -N "" -f "$SANDBOX_KEY" >/dev/null
      echo "Created $SANDBOX_KEY in $CONTAINER"
    fi
    public_key
    ;;
  user)
    require_machine
    wait_machine
    key=$(public_key) || die "No public key in $CONTAINER. Run: pnpm hermes:sandbox:key $AGENT${PROFILE:+ -p $PROFILE}"
    case "$key" in
      ssh-ed25519\ *) ;;
      *) die "The public key in $CONTAINER is not an ed25519 key." ;;
    esac
    printf '%s\n' "$key" | orb -m "$SANDBOX" -u root sh -c '
      set -eu
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y openssh-server
      mkdir -p /etc/ssh/sshd_config.d
      echo "PasswordAuthentication no" > /etc/ssh/sshd_config.d/00-hermes.conf
      id -u agent >/dev/null 2>&1 || useradd -m -s /bin/bash agent
      mkdir -p /home/agent/.ssh
      cat > /home/agent/.ssh/authorized_keys
      chown -R agent:agent /home/agent/.ssh
      chmod 700 /home/agent /home/agent/.ssh
      chmod 600 /home/agent/.ssh/authorized_keys
      systemctl enable ssh
      systemctl restart ssh
    '
    echo "Sandbox user $SANDBOX_USER is ready in $SANDBOX"
    ;;
  test)
    require_machine
    require_running
    docker exec -u hermes "$CONTAINER" test -f "$SANDBOX_KEY" ||
      die "No SSH key in $CONTAINER. Run: pnpm hermes:sandbox:key $AGENT${PROFILE:+ -p $PROFILE}"
    connection_ok || die "SSH test failed for $SANDBOX_USER@$SANDBOX.orb.local. See Troubleshooting in docs/Hermes Agent/Installation.md."
    echo "$SANDBOX"
    echo "$SANDBOX_USER"
    write_checks
    ;;
  switch)
    require_machine
    require_running
    docker exec -u hermes "$CONTAINER" test -f "$SANDBOX_KEY" ||
      die "No SSH key in $CONTAINER. Run: pnpm hermes:sandbox:key $AGENT${PROFILE:+ -p $PROFILE}"
    shared_flag=
    [ "$SHARED" = 1 ] && shared_flag=" --shared"
    connection_ok || die "SSH test failed. Run: pnpm hermes:sandbox:test $AGENT${PROFILE:+ -p $PROFILE}$shared_flag"
    ensure_write_root
    hermes_cli config set TERMINAL_SSH_HOST "$SANDBOX.orb.local"
    hermes_cli config set TERMINAL_SSH_USER "$SANDBOX_USER"
    hermes_cli config set TERMINAL_SSH_KEY "$SANDBOX_KEY"
    hermes_cli config set terminal.ssh_sync_files false
    hermes_cli config set terminal.ssh_passthrough_env false
    hermes_cli config set terminal.backend ssh
    sh "$ROOT/scripts/hermes-agent.sh" start "$AGENT"
    sh "$ROOT/scripts/hermes-agent.sh" restart "$AGENT"
    echo "Switched $AGENT${PROFILE:+ profile $PROFILE} to $SANDBOX"
    ;;
  verify)
    require_running
    if [ -n "$PROFILE" ]; then
      hermes_cli doctor
    else
      sh "$ROOT/scripts/hermes-agent.sh" doctor "$AGENT"
    fi
    connection_ok || die "SSH test failed for $SANDBOX_USER@$SANDBOX.orb.local."
    if ssh_sandbox 'ls /opt/data/.env' >/dev/null 2>&1; then
      die "The sandbox can still read /opt/data/.env."
    fi
    echo "Sandbox $SANDBOX is in use as $SANDBOX_USER, and /opt/data/.env is hidden."
    echo "Start a new chat and ask the agent to run: hostname; whoami; ls /opt/data/.env"
    ;;
  undo)
    require_running
    hermes_cli config set terminal.backend local
    sh "$ROOT/scripts/hermes-agent.sh" restart "$AGENT"
    echo "Restored the local terminal backend for $AGENT${PROFILE:+ profile $PROFILE}"
    ;;
  delete)
    machine_exists || die "Sandbox $SANDBOX does not exist."
    if [ "$FORCE" != 1 ]; then
      [ -t 0 ] || die "Refusing to delete $SANDBOX without a TTY. Pass --force to skip the prompt."
      printf 'Type %s to delete the sandbox: ' "$SANDBOX"
      read -r answer
      [ "$answer" = "$SANDBOX" ] || die "Sandbox $SANDBOX was kept."
    fi
    orb delete -f "$SANDBOX"
    echo "Deleted sandbox $SANDBOX"
    ;;
  mount)
    require_machine
    value=$(orb_mounts_value)
    [ -n "$value" ] || die "No project mounts for $AGENT. Pass a Compose workspace bind, or omit --no-mount."
    while IFS=$(printf '\t') read -r source target; do
      [ -n "$source" ] || continue
      [ -d "$source" ] || die "Missing project directory $source"
    done <<EOF
$MOUNTS
EOF
    orb config set "machine.$SANDBOX.mounts" "$value"
    orb restart "$SANDBOX"
    wait_machine
    echo "Mounted $value in $SANDBOX"
    ;;
  clone)
    require_machine
    [ -n "$MOUNTS" ] || die "No project path for $AGENT in docker/hermes/docker-compose.yml."
    while IFS=$(printf '\t') read -r source target; do
      [ -n "$target" ] || continue
      orb -m "$SANDBOX" -u root install -d -o "$SANDBOX_USER" -g "$SANDBOX_USER" "$target"
      echo "Created $target in $SANDBOX"
    done <<EOF
$MOUNTS
EOF
    ;;
  *)
    die "Unknown Hermes sandbox command: ${cmd:-<empty>}"
    ;;
esac
