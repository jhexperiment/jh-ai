#!/bin/sh
# Run a Hermes agent's shell in an OrbStack sandbox. See docs/Hermes Agent/Installation.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"

COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
SANDBOX_USER=agent
SANDBOX_HOME=/home/agent
LOCK_HOST=not-ready.invalid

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

DEDICATED_PROFILE=""
shared_flag=""
if [ "$SHARED" = 1 ]; then
  shared_flag=" --shared"
else
  DEDICATED_PROFILE=$PROFILE
fi
shared_args="${PROFILE:+ -p $PROFILE}$shared_flag"

# Read this agent's container name and workspace mounts from Compose.
settings=$(docker compose -f "$COMPOSE_FILE" config --format json | python3 -c '
import json, sys
name, profile = sys.argv[1], sys.argv[2]
services = json.load(sys.stdin)["services"]
svc = services.get(name)
if svc is None:
    sys.exit(3)
container = svc.get("container_name") or ""
if not container:
    sys.exit(4)
# A dedicated profile sandbox must not get a name that another agent could use.
if profile:
    suffix = profile if name == "hermes" else name + "-" + profile
    if suffix in services or (name == "hermes" and any(suffix.startswith(s + "-") for s in services)):
        sys.exit(5)
write_root = (svc.get("environment") or {}).get("HERMES_WRITE_SAFE_ROOT") or ""
print(container)
print(write_root)
for vol in svc.get("volumes", []):
    target = vol.get("target") or ""
    source = vol.get("source") or ""
    if vol.get("type") == "bind" and target != "/opt/data" and source and target:
        print(source + "\t" + target)
' "$AGENT" "$DEDICATED_PROFILE") || {
  case $? in
    3) die "No '$AGENT' service in docker/hermes/docker-compose.yml. Add one first (see docs/Hermes Agent/Docker.md)." ;;
    4) die "Service '$AGENT' needs a container_name." ;;
    5) die "A sandbox for profile '$PROFILE' would clash with another agent's sandbox name. Rename the profile, or give it its own container." ;;
    *) die "Could not read docker/hermes/docker-compose.yml." ;;
  esac
}

CONTAINER=$(printf '%s\n' "$settings" | sed -n 1p)
WRITE_ROOT=$(printf '%s\n' "$settings" | sed -n 2p)
MOUNTS=$(printf '%s\n' "$settings" | sed -n '3,$p')

# Dedicated profile sandboxes stay separate from the agent sandbox.
# Profiles of other agents include the agent name, because two agents can use the
# same profile name.
if [ -n "$DEDICATED_PROFILE" ]; then
  if [ "$AGENT" = hermes ]; then
    SANDBOX="hermes-sandbox-$PROFILE"
  else
    SANDBOX="hermes-sandbox-$AGENT-$PROFILE"
  fi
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
    -o ConnectTimeout=10 \
    "$SANDBOX_USER@$SANDBOX.orb.local" "$@"
}

# A new machine has a new host key, and SSH refuses a changed one.
forget_host_key() {
  if ! docker ps --format '{{.Names}}' | grep -qx -- "$CONTAINER"; then
    echo "Container $CONTAINER is not running, so its saved host key for $SANDBOX was kept." >&2
    echo "If SSH later reports a changed host key, run: docker exec -u hermes $CONTAINER ssh-keygen -R $SANDBOX.orb.local" >&2
    return 0
  fi
  # This fails when nothing has been saved yet, which is fine.
  docker exec -u hermes "$CONTAINER" ssh-keygen -R "$SANDBOX.orb.local" >/dev/null 2>&1 || true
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
    if in_service and stripped.startswith("HERMES_WRITE_SAFE_ROOT:"):
        found = True
        prefix, value = line.split("HERMES_WRITE_SAFE_ROOT:", 1)
        current = value.strip()
        if any(char in current for char in " \"'#"):
            sys.exit(f"Could not edit HERMES_WRITE_SAFE_ROOT for {service} in docker/hermes/docker-compose.yml. Add {home} to it, then retry.")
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

# After switching, warn if the service leaves the file tools with the image default.
warn_no_write_root() {
  [ -z "$WRITE_ROOT" ] || return 0
  wanted="/opt/data:$SANDBOX_HOME"
  if [ "$AUTO_MOUNT" = 1 ] && [ -n "$MOUNTS" ]; then
    wanted="$wanted:$(printf '%s\n' "$MOUNTS" | cut -f 2 | paste -sd: -)"
  fi
  cat >&2 <<EOF

WARNING: service '$AGENT' sets no HERMES_WRITE_SAFE_ROOT, so the Hermes file tools cannot write anywhere in $SANDBOX.
Add this under 'environment:' for '$AGENT' in docker/hermes/docker-compose.yml:
  HERMES_WRITE_SAFE_ROOT: $wanted
Then run: pnpm hermes:agent:start $AGENT
EOF
}

connection_ok() {
  output=$(ssh_sandbox 'hostname; whoami') || return 1
  host=$(printf '%s\n' "$output" | sed -n 1p)
  user=$(printf '%s\n' "$output" | sed -n 2p)
  [ "$host" = "$SANDBOX" ] && [ "$user" = "$SANDBOX_USER" ]
}

# Check each project path from Compose, whether it is mounted or cloned.
write_checks() {
  if [ "$AUTO_MOUNT" != 1 ] || [ -z "$MOUNTS" ]; then
    echo "No project to check"
    return 0
  fi
  while IFS=$(printf '\t') read -r source target; do
    [ -n "$target" ] || continue
    result=$(ssh_sandbox "d='$target'; [ -d \"\$d\" ] || { echo missing; exit 0; }; f=\"\$d/.sandbox-test\"; touch \"\$f\" && rm \"\$f\" && echo writable") || result=failed
    case "$result" in
      writable) echo "writable $target" ;;
      missing) die "$target is not in $SANDBOX. Run hermes:sandbox:mount or hermes:sandbox:clone, or pass --no-mount if the sandbox has no project." ;;
      *) die "Sandbox user cannot write to $target. See Give the sandbox a project in docs/Hermes Agent/Installation.md." ;;
    esac
  done <<EOF
$MOUNTS
EOF
}

# Confirm that Hermes is configured to use this sandbox.
expect_config() {
  actual=$(hermes_cli config get "$1" 2>/dev/null) || actual="not set"
  [ "$actual" = "$2" ] ||
    die "$1 is '$actual', expected '$2'. Run: pnpm hermes:sandbox:switch $AGENT${PROFILE:+ -p $PROFILE}$shared_flag"
}

# OrbStack's --isolate-network also blocks SSH from the Hermes container, so the
# sandbox blocks its own outgoing connections instead. Replies to Hermes, DNS, and
# the IPv4 internet stay open. Only root in the sandbox can change the rules, and
# SSH does not start without them.
install_firewall() {
  orb -m "$SANDBOX" -u root sh -c '
    set -eu
    if ! command -v nft >/dev/null 2>&1; then
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y nftables
    fi
    cat > /etc/hermes-sandbox.nft <<"RULES"
table inet hermes_sandbox
delete table inet hermes_sandbox
table inet hermes_sandbox {
  chain output {
    type filter hook output priority 0; policy accept;
    oifname "lo" accept
    ct state established,related accept
    udp dport { 53, 67 } accept
    tcp dport 53 accept
    icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
    meta nfproto ipv6 reject
    ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3 } reject
  }
}
RULES
    nft -c -f /etc/hermes-sandbox.nft
    cat > /etc/systemd/system/hermes-sandbox-firewall.service <<"UNIT"
[Unit]
Description=Block sandbox access to the Mac and local networks
DefaultDependencies=no
Wants=network-pre.target
Before=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/hermes-sandbox.nft

[Install]
WantedBy=sysinit.target
UNIT
    mkdir -p /etc/systemd/system/ssh.service.d
    cat > /etc/systemd/system/ssh.service.d/hermes-firewall.conf <<"DROPIN"
[Unit]
Requires=hermes-sandbox-firewall.service
After=hermes-sandbox-firewall.service
DROPIN
    systemctl daemon-reload
    systemctl enable hermes-sandbox-firewall.service
    systemctl restart hermes-sandbox-firewall.service
  ' </dev/null
}

sandbox_root() {
  orb -m "$SANDBOX" -u root bash -c "$1" </dev/null >/dev/null 2>&1
}

# OrbStack's own SSH server on the Mac (port 32222) is the test target.
firewall_blocks() {
  sandbox_root 'nft list table inet hermes_sandbox' || return 1
  ! sandbox_root 'timeout 5 bash -c "</dev/tcp/host.orb.internal/32222"'
}

internet_ok() {
  tries=0
  until sandbox_root 'timeout 5 bash -c "</dev/tcp/github.com/443"'; do
    tries=$((tries + 1))
    [ "$tries" -lt 10 ] || return 1
    sleep 1
  done
}

require_firewall() {
  firewall_blocks || die "The firewall in $SANDBOX is missing or not working. Run: pnpm hermes:sandbox:firewall $AGENT${PROFILE:+ -p $PROFILE}$shared_flag"
}

# Load the rules before turning off OrbStack's isolation, then restart to prove
# that they survive a restart.
setup_firewall() {
  install_firewall
  orb config set "machine.$SANDBOX.isolate_network" false >/dev/null
  orb restart "$SANDBOX"
  wait_machine
  if ! internet_ok; then
    die "$SANDBOX has no internet access with the firewall on."
  fi
  if ! firewall_blocks; then
    orb stop "$SANDBOX"
    die "The firewall in $SANDBOX is not blocking your Mac, so the sandbox was stopped."
  fi
  echo "Firewall on: $SANDBOX can reach the internet but not your Mac or local networks."
}

# A project mounted from the Mac shares its .git, where an agent could plant a hook
# that later runs on the Mac. This service covers .git with an empty, read-only
# folder. It runs before cron and user services, and SSH does not start without it.
GIT_BLOCK=hermes-sandbox-git-block

git_targets() {
  if [ "$AUTO_MOUNT" = 1 ]; then
    printf '%s\n' "$MOUNTS" | cut -f 2 | sed '/^$/d'
  fi
}

require_git_targets() {
  [ -n "$(git_targets)" ] ||
    die "No project mounts for $AGENT${PROFILE:+ -p $PROFILE} in $SANDBOX, so there is no .git to block. Dedicated profile sandboxes and --no-mount have none."
}

git_block_installed() {
  sandbox_root "test -e /etc/systemd/system/$GIT_BLOCK.service"
}

# Print "<state><tab><project>" for each project. States: local (not from the Mac),
# absent, no-git, or mac. Anything not on the sandbox's own disk counts as the Mac.
git_project_states() {
  git_targets | orb -m "$SANDBOX" -u root sh -c '
    while IFS= read -r target; do
      if [ ! -d "$target" ]; then state=absent
      elif [ "$(findmnt -n -o TARGET -T "$target")" = / ]; then state=local
      elif [ -L "$target/.git" ] || [ ! -d "$target/.git" ]; then state=no-git
      else state=mac
      fi
      printf "%s\t%s\n" "$state" "$target"
    done
  '
}

# Test as the agent, without writing: a failed block would expose the real .git.
git_agent_states() {
  orb -m "$SANDBOX" -u "$SANDBOX_USER" sh -c '
    while IFS= read -r target; do
      git="$target/.git"
      if ls -A "$git" >/dev/null 2>&1 || [ -r "$git" ] || [ -w "$git" ] || [ -x "$git" ]; then state=open
      elif [ -d "$git" ]; then state=blocked
      else state=missing
      fi
      printf "%s\t%s\n" "$state" "$target"
    done
  '
}

# Takes projects on stdin. Succeeds only if the agent is kept out of every .git.
git_agent_blocked() {
  wanted=$(cat)
  [ -n "$wanted" ] || return 1
  states=$(printf '%s\n' "$wanted" | git_agent_states) || states=""
  blocked=0
  while IFS= read -r target; do
    if printf '%s\n' "$states" | grep -qxF -- "blocked$(printf '\t')$target"; then
      echo "blocked $target/.git"
    else
      echo "NOT BLOCKED $target/.git" >&2
      blocked=1
    fi
  done <<EOF
$wanted
EOF
  return "$blocked"
}

# Nothing makes SSH depend on the service yet, so a failure here cannot lock it out.
install_git_block() {
  printf '%s\n' "$1" | orb -m "$SANDBOX" -u root sh -c '
    set -eu
    name=hermes-sandbox-git-block
    cat > "/etc/$name.conf"
    cat > "/usr/local/sbin/$name" <<"HELPER"
#!/bin/sh
# Installed by scripts/hermes-sandbox.sh in jh-ai. Usage: start | stop
LIST=/etc/hermes-sandbox-git-block.conf
SOURCE=hermes-git-block

covered() {
  [ "$(stat -f -c %T "$1" 2>/dev/null)" = tmpfs ] && [ "$(stat -c %a "$1")" = 0 ]
}

failed=0
case "${1:-}" in
  start)
    while IFS= read -r target; do
      git="$target/.git"
      # A clone on the sandbox disk needs its own .git and cannot reach the Mac.
      if [ ! -d "$target" ] || [ "$(findmnt -n -o TARGET -T "$target")" = / ]; then
        echo "$target is not mounted from the Mac. Skipped."
        continue
      fi
      covered "$git" && continue
      if [ -L "$git" ] || [ ! -d "$git" ]; then
        echo "$git is missing or not a directory." >&2
        failed=1
        continue
      fi
      mount -t tmpfs -o ro,mode=000 "$SOURCE" "$git" && covered "$git" || failed=1
    done < "$LIST"
    ;;
  stop)
    while IFS= read -r target; do
      while covered "$target/.git"; do
        umount "$target/.git" || { failed=1; break; }
      done
    done < "$LIST"
    # A cover follows a .git folder that was renamed on the Mac.
    for mounted in $(findmnt -rn -S "$SOURCE" -o TARGET); do
      umount "$(printf "%b" "$mounted")" || failed=1
    done
    ;;
  *)
    echo "Usage: $0 start|stop" >&2
    exit 2
    ;;
esac
exit "$failed"
HELPER
    chmod 755 "/usr/local/sbin/$name"
    cat > "/etc/systemd/system/$name.service" <<"UNIT"
[Unit]
Description=Hide .git of projects mounted from the Mac
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/hermes-sandbox-git-block start
ExecStop=/usr/local/sbin/hermes-sandbox-git-block stop

[Install]
WantedBy=sysinit.target
UNIT
    # Replace the hand-made version. Disable it first, so stopping it leaves SSH up.
    old=hide-jh-ai-git.service
    if [ -e "/etc/systemd/system/$old" ]; then
      systemctl disable "$old"
      systemctl daemon-reload
      systemctl stop "$old"
      rm -f "/etc/systemd/system/$old"
    fi
    systemctl daemon-reload
    # SSH connections after a failed start can use up the service start limit.
    systemctl reset-failed "$name.service" 2>/dev/null || true
    systemctl start "$name.service"
    # The service may have been running already, with an older project list.
    "/usr/local/sbin/$name" start
  '
}

# Gate ssh.service only. ssh.socket may still listen, but it can only start
# ssh.service, so it drops the connection and then fails as well.
enable_git_block() {
  orb -m "$SANDBOX" -u root sh -c '
    set -eu
    name=hermes-sandbox-git-block
    mkdir -p /etc/systemd/system/ssh.service.d
    cat > /etc/systemd/system/ssh.service.d/hermes-git-block.conf <<"DROPIN"
[Unit]
Requires=hermes-sandbox-git-block.service
After=hermes-sandbox-git-block.service
DROPIN
    systemctl daemon-reload
    systemctl enable "$name.service"
    systemctl reset-failed ssh.service ssh.socket 2>/dev/null || true
    systemctl start ssh.service
  ' </dev/null
}

# Drop the SSH requirement before stopping anything, so SSH stays up.
remove_git_block() {
  orb -m "$SANDBOX" -u root sh -c '
    name=hermes-sandbox-git-block
    old=hide-jh-ai-git.service
    failed=0
    rm -f /etc/systemd/system/ssh.service.d/hermes-git-block.conf || failed=1
    for unit in "$name.service" "$old"; do
      [ -e "/etc/systemd/system/$unit" ] || continue
      systemctl disable "$unit" || failed=1
    done
    systemctl daemon-reload || failed=1
    for unit in "$old" "$name.service"; do
      [ -e "/etc/systemd/system/$unit" ] || continue
      systemctl stop "$unit" || failed=1
    done
    if [ -x "/usr/local/sbin/$name" ] && [ -e "/etc/$name.conf" ]; then
      "/usr/local/sbin/$name" stop || failed=1
    fi
    rm -f "/etc/systemd/system/$name.service" "/etc/systemd/system/$old" \
      "/usr/local/sbin/$name" "/etc/$name.conf" || failed=1
    systemctl daemon-reload || failed=1
    systemctl reset-failed "$name.service" "$old" ssh.service ssh.socket 2>/dev/null
    if systemctl cat ssh.service >/dev/null 2>&1; then
      systemctl start ssh.service || failed=1
    fi
    exit "$failed"
  ' </dev/null
}

abort_git_block() {
  echo "$1 Removing the block again." >&2
  remove_git_block ||
    die "Could not remove it completely. Before you restart $SANDBOX, run: pnpm hermes:sandbox:git:unblock $AGENT$shared_args"
  die "The .git folders in $SANDBOX are NOT blocked. SSH does not depend on the block."
}

# The service must also be active now and required by SSH at the next start.
git_service_ok() {
  sandbox_root "
    for try in 1 2 3 4 5 6 7 8 9 10; do
      state=\$(systemctl is-active $GIT_BLOCK.service)
      case \"\$state\" in active|failed) break ;; esac
      sleep 1
    done
    [ \"\$state\" = active ] &&
      systemctl is-enabled --quiet $GIT_BLOCK.service &&
      systemctl show ssh.service -p Requires | grep -q $GIT_BLOCK.service"
}

check_git_block() {
  if ! git_block_installed; then
    echo "The .git block is not installed in $SANDBOX." >&2
    return 1
  fi
  result=0
  if ! git_service_ok; then
    echo "The $GIT_BLOCK service in $SANDBOX is not running, or SSH does not wait for it." >&2
    result=1
  fi
  projects=$(git_project_states) || return 1
  printf '%s\n' "$projects" | awk -F '\t' '
    $1 == "local" || $1 == "absent" { print $2 " is not mounted from your Mac, so it is not blocked" }'
  on_mac=$(printf '%s\n' "$projects" | awk -F '\t' '$1 == "mac" || $1 == "no-git" { print $2 }')
  if [ -z "$on_mac" ]; then
    echo "No project in $SANDBOX is mounted from your Mac." >&2
    return 1
  fi
  printf '%s\n' "$on_mac" | git_agent_blocked || result=1
  return "$result"
}

# The block fails at the next start if a listed project has no .git folder, and
# then SSH stays off. Catch that on the Mac before a restart.
check_git_before_restart() {
  git_block_installed || return 0
  listed=$(orb -m "$SANDBOX" -u root cat "/etc/$GIT_BLOCK.conf" </dev/null) || die "Could not read the .git block settings in $SANDBOX."
  while IFS=$(printf '\t') read -r source target; do
    [ -n "$source" ] || continue
    printf '%s\n' "$listed" | grep -qxF -- "$target" || continue
    if [ -L "$source/.git" ] || [ ! -d "$source/.git" ]; then
      die "$source has no .git folder, so the .git block would keep SSH off after a restart. Restore it, or run: pnpm hermes:sandbox:git:unblock $AGENT$shared_args"
    fi
  done <<EOF
$MOUNTS
EOF
}

check_git_after_restart() {
  git_block_installed || return 0
  # A profile sandbox or --no-mount has no projects to check.
  [ -n "$(git_targets)" ] || return 0
  check_git_block ||
    die "$SANDBOX restarted, but the .git block does not cover every mounted project. Run: pnpm hermes:sandbox:git:block $AGENT$shared_args"
}

case "$cmd" in
  # A new profile is live at once and can copy the parent's sandbox settings, so
  # lock it in the same container command. The reserved .invalid host never
  # resolves, and Hermes does not fall back to a local shell when SSH fails.
  profile-create)
    [ -n "$PROFILE" ] || die "Usage: pnpm hermes:profile:create <agent> -p <profile>"
    [ "$SHARED" = 0 ] || die "Create the profile without --shared, then run: pnpm hermes:sandbox:switch $AGENT -p $PROFILE --shared"
    require_running
    docker exec "$CONTAINER" sh -c '
      hermes profile create "$1" --no-alias || exit 1
      hermes -p "$1" config set TERMINAL_SSH_HOST "$2" &&
        hermes -p "$1" config set TERMINAL_SSH_USER "$3" &&
        hermes -p "$1" config set terminal.backend ssh || exit 2
    ' sh "$PROFILE" "$LOCK_HOST" "$SANDBOX_USER" </dev/null || {
      [ $? -ne 2 ] || die "Profile $PROFILE was created but NOT locked. Delete it: docker exec -it $CONTAINER hermes profile delete $PROFILE"
      die "Could not create profile $PROFILE."
    }
    expect_config terminal.backend ssh
    expect_config TERMINAL_SSH_HOST "$LOCK_HOST"
    echo "Created $PROFILE in $CONTAINER. Its commands are locked until you run hermes:sandbox:switch."
    echo "Next: pnpm hermes:sandbox:create $AGENT -p $PROFILE"
    ;;
  create)
    if [ "$SHARED" = 1 ]; then
      die "Create the agent sandbox instead: pnpm hermes:sandbox:create $AGENT"
    fi
    orb config set machines.expose_ports_to_lan false >/dev/null
    if machine_exists; then
      require_machine
      echo "Sandbox $SANDBOX already exists. To add or repair its firewall, run: pnpm hermes:sandbox:firewall $AGENT${PROFILE:+ -p $PROFILE}"
    else
      # Optional limits and cloud-init data. Isolation and mounts never come from YAML.
      VM_DISTRO=ubuntu
      VM_USER_DATA=""
      set -- orb create --isolated
      if [ -f "$ROOT/vms/$SANDBOX.yml" ]; then
        . "$ROOT/scripts/vm-config.sh"
        load_vm_config "$SANDBOX" sandbox
        [ -z "$VM_MEMORY" ] || set -- "$@" --memory "$VM_MEMORY"
        [ -z "$VM_CPUS" ] || set -- "$@" --cpus "$VM_CPUS"
        [ -z "$VM_DISK" ] || set -- "$@" --disk "$VM_DISK"
        [ -z "$VM_USER_DATA" ] || set -- "$@" -c "$VM_USER_DATA"
      fi
      if [ "$AUTO_MOUNT" = 1 ] && [ -n "$MOUNTS" ]; then
        while IFS=$(printf '\t') read -r source target; do
          [ -n "$source" ] || continue
          [ -d "$source" ] || die "Missing project directory $source"
          set -- "$@" --mount "$source:$target"
        done <<EOF
$MOUNTS
EOF
      fi
      set -- "$@" "$VM_DISTRO" "$SANDBOX"
      "$@"
      wait_machine
      forget_host_key
      # cloud-init and the firewall setup both use apt.
      if [ -n "$VM_USER_DATA" ]; then
        wait_cloud_init "$SANDBOX" "pnpm hermes:sandbox:delete $AGENT${PROFILE:+ -p $PROFILE}"
      fi
      setup_firewall
      echo "Created sandbox $SANDBOX"
    fi
    echo "OrbStack machine ports stay private (machines.expose_ports_to_lan=false)."
    ;;
  firewall)
    require_machine
    wait_machine
    check_git_before_restart
    setup_firewall
    check_git_after_restart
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
    connection_ok || die "SSH test failed. Run: pnpm hermes:sandbox:test $AGENT${PROFILE:+ -p $PROFILE}$shared_flag"
    require_firewall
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
    warn_no_write_root
    ;;
  verify)
    require_running
    # Doctor also fails on issues unrelated to the sandbox, such as missing optional keys.
    if ! hermes_cli doctor; then
      echo "Hermes doctor listed issues above. They may not involve the sandbox."
    fi
    echo
    echo "Sandbox checks:"
    expect_config terminal.backend ssh
    expect_config TERMINAL_SSH_HOST "$SANDBOX.orb.local"
    expect_config TERMINAL_SSH_USER "$SANDBOX_USER"
    connection_ok || die "SSH test failed for $SANDBOX_USER@$SANDBOX.orb.local."
    if ssh_sandbox 'ls /opt/data/.env' >/dev/null 2>&1; then
      die "The sandbox can still read /opt/data/.env."
    fi
    require_firewall
    echo "The firewall blocks $SANDBOX from your Mac."
    echo "Hermes is configured to use $SANDBOX as $SANDBOX_USER, and /opt/data/.env is hidden."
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
    forget_host_key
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
    wait_machine
    check_git_before_restart
    orb config set "machine.$SANDBOX.mounts" "$value"
    orb restart "$SANDBOX"
    wait_machine
    echo "Mounted $value in $SANDBOX"
    check_git_after_restart
    ;;
  clone)
    require_machine
    [ -n "$MOUNTS" ] || die "No project path for $AGENT in docker/hermes/docker-compose.yml."
    wait_machine
    if git_block_installed && git_project_states | grep -q "^mac"; then
      die "The project in $SANDBOX is mounted from your Mac and its .git is blocked. Clone only into a sandbox without mounts."
    fi
    while IFS=$(printf '\t') read -r source target; do
      [ -n "$target" ] || continue
      orb -m "$SANDBOX" -u root install -d -o "$SANDBOX_USER" -g "$SANDBOX_USER" "$target"
      echo "Created $target in $SANDBOX"
    done <<EOF
$MOUNTS
EOF
    ;;
  git-block)
    require_git_targets
    require_machine
    wait_machine
    sandbox_root "id -u $SANDBOX_USER" || die "$SANDBOX has no '$SANDBOX_USER' user yet. Run: pnpm hermes:sandbox:user $AGENT${PROFILE:+ -p $PROFILE}"
    projects=$(git_project_states) || die "Could not read the projects in $SANDBOX. Nothing was changed."
    to_block=""
    while IFS=$(printf '\t') read -r state target; do
      case "$state" in
        mac) to_block="$to_block$target
" ;;
        no-git) die "$target/.git is missing or is not a folder, so it cannot be blocked. Nothing was changed." ;;
        *) echo "Skipping $target: it is not mounted from your Mac." ;;
      esac
    done <<EOF
$projects
EOF
    to_block=${to_block%?}
    [ -n "$to_block" ] || die "No project in $SANDBOX is mounted from your Mac. A clone needs its own .git, so there is nothing to block. Nothing was changed."
    install_git_block "$to_block" || abort_git_block "Installing the .git block failed."
    printf '%s\n' "$to_block" | git_agent_blocked || abort_git_block "The agent can still open .git."
    enable_git_block || abort_git_block "SSH could not be made to wait for the .git block."
    echo "The .git block is on in $SANDBOX. Git does not work there for these projects."
    echo "Programs that were already running may still have .git open. Restart once to end them, then check:"
    echo "  orb restart $SANDBOX"
    echo "  pnpm hermes:sandbox:git:check $AGENT$shared_args"
    ;;
  git-check)
    require_git_targets
    require_machine
    wait_machine
    check_git_block || die "The .git block in $SANDBOX is NOT fully working. Run: pnpm hermes:sandbox:git:block $AGENT$shared_args"
    echo "The .git block in $SANDBOX works, and SSH does not start without it."
    ;;
  git-unblock)
    require_machine
    wait_machine
    remove_git_block || die "Could not remove the .git block completely. Run: orb restart $SANDBOX, then run this again."
    echo "Removed the .git block from $SANDBOX. The agent can change .git in mounted projects again."
    ;;
  *)
    die "Unknown Hermes sandbox command: ${cmd:-<empty>}"
    ;;
esac
