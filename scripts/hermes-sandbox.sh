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
  die "Usage: scripts/hermes-sandbox.sh <command> <agent> [-p profile] [--shared] [--no-mount] [--force] [--ca file]"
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
CA_FILE="$HOME/Downloads/ca.pem"
REPO=""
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
    --ca)
      [ $# -ge 2 ] || die "--ca needs a file."
      # pnpm runs scripts from the repo root, so resolve against the caller's directory.
      case "$2" in
        /*) CA_FILE=$2 ;;
        *) CA_FILE="${INIT_CWD:-$PWD}/$2" ;;
      esac
      shift 2
      ;;
    -*) die "Unknown option: $1" ;;
    *)
      if [ -z "$AGENT" ]; then
        AGENT=$1
      else
        # Only the Agent Vault tests take a second argument, the repository.
        case "$cmd" in
          vault-test | vault-test-push) [ -z "$REPO" ] || die "Unexpected argument: $1" ;;
          *) die "Unexpected argument: $1" ;;
        esac
        REPO=$1
      fi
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
        if any(char in source + target for char in "\t\n"):
            sys.exit(6)
        print(source + "\t" + target)
' "$AGENT" "$DEDICATED_PROFILE") || {
  case $? in
    3) die "No '$AGENT' service in docker/hermes/docker-compose.yml. Add one first (see docs/Hermes Agent/Docker.md)." ;;
    4) die "Service '$AGENT' needs a container_name." ;;
    5) die "A sandbox for profile '$PROFILE' would clash with another agent's sandbox name. Rename the profile, or give it its own container." ;;
    6) die "A project path of '$AGENT' in docker/hermes/docker-compose.yml contains a tab or a newline. Rename the folder." ;;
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
  machine_exists || die "Sandbox $SANDBOX does not exist. Run: pnpm hermes:sandbox:create $AGENT${DEDICATED_PROFILE:+ -p $DEDICATED_PROFILE}"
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
# that later runs on the Mac. This service covers every .git in the project: folders
# with an empty, read-only tmpfs, and the .git files of submodules with an empty file.
# It runs before cron and user services, and SSH does not start without it.
GIT_BLOCK=hermes-sandbox-git-block

# The program that runs in the sandbox. It is installed for start and stop. The other
# commands only look, and run from here, so they also work with an older install.
git_helper() {
  cat <<'HELPER'
#!/bin/sh
# Installed by scripts/hermes-sandbox.sh in jh-ai. The service uses start and stop.
LC_ALL=C
export LC_ALL
CONF=/etc/hermes-sandbox-git-block.conf     # one mounted project per line
NESTED=/etc/hermes-sandbox-git-block.nested # file|dir <tab> project <tab> .git path
EMPTY=/etc/hermes-sandbox-git-block.empty   # covers .git files
SOURCE=hermes-git-block
TAB=$(printf '\t')

# Anything not on the sandbox's own disk counts as the Mac. A clone on the sandbox
# disk needs its own .git and cannot reach the Mac.
from_mac() {
  [ -d "$1" ] && [ "$(findmnt -n -o TARGET -T "$1")" != / ]
}

covered_dir() {
  [ "$(stat -f -c %T "$1" 2>/dev/null)" = tmpfs ] && [ "$(stat -c %a "$1")" = 0 ]
}

covered() {
  covered_dir "$1" || { [ -f "$EMPTY" ] && [ "$1" -ef "$EMPTY" ]; }
}

# The ID of the mount that a folder is reached through.
mount_id() {
  awk '/^mnt_id/ { print $2 }' /proc/self/fdinfo/0 < "$1"
}

# Folders between the project and a .git, from the top down.
parents() {
  dir=$1
  rest=${2#"$1"/}
  while :; do
    case "$rest" in */*) ;; *) break ;; esac
    dir=$dir/${rest%%/*}
    rest=${rest#*/}
    printf '%s\n' "$dir"
  done
}

pinned() {
  [ "$(mount_id "$1")" != "$(mount_id "${1%/*}")" ]
}

all_pinned() {
  parents "$1" "$2" | while IFS= read -r dir; do
    pinned "$dir" || exit 1
  done
}

# A mounted folder cannot be renamed or deleted, so a submodule cannot be moved away
# and replaced. --rbind keeps mounts inside it in view. In a shared peer group, every
# level would double the number of mounts below it, so each pin gets its own group.
pin() {
  pinned "$1" && return 0
  mount --rbind "$1" "$1" && mount --make-private "$1" && mount --make-shared "$1" && pinned "$1"
}

cover_dir() {
  covered_dir "$1" && return 0
  mount -t tmpfs -o ro,mode=000 "$SOURCE" "$1" && covered_dir "$1"
}

cover_file() {
  covered "$1" && return 0
  [ -f "$EMPTY" ] || { : > "$EMPTY" && chmod 000 "$EMPTY"; }
  mount -o bind,ro "$EMPTY" "$1" && covered "$1"
}

# No part of the path may be a symlink, which could lead out of the project.
real_path() {
  [ ! -L "$2" ] || return 1
  parents "$1" "$2" | while IFS= read -r dir; do
    [ -d "$dir" ] && [ ! -L "$dir" ] || exit 1
  done
}

cover_nested() {
  if ! real_path "$1" "$2" || { [ ! -f "$2" ] && [ ! -d "$2" ]; }; then
    # Removed or changed on the Mac. This must not keep SSH off.
    printf 'WARNING: %s is gone. Skipped.\n' "$2" >&2
    return 0
  fi
  parents "$1" "$2" | while IFS= read -r dir; do
    pin "$dir" || exit 1
  done || return 1
  if [ -d "$2" ]; then cover_dir "$2"; else cover_file "$2"; fi
}

# Print the mounts of this service, newest first. A pin is a folder in a listed
# project that is mounted on itself.
our_mounts() {
  PROJECTS=$(cat "$CONF" 2>/dev/null) awk '
    function plain(s) {
      gsub(/\\040/, " ", s); gsub(/\\043/, "#", s); gsub(/\\134/, "\\", s)
      return s
    }
    function in_project(path,   i) {
      for (i = 1; i <= count; i++) if (path == project[i]) return 0
      for (i = 1; i <= count; i++) if (project[i] != "" && index(path, project[i] "/") == 1) return 1
      return 0
    }
    BEGIN { count = split(ENVIRON["PROJECTS"], project, "\n") }
    {
      id[NR] = $1; up[NR] = $2; dev[$1] = $3; root[$1] = $4; point[$1] = $5
      for (i = 7; $i != "-"; i++);
      cover[$1] = ($(i + 1) == "tmpfs" && $(i + 2) == "hermes-git-block") || $4 ~ /\/hermes-sandbox-git-block\.empty(\/\/deleted)?$/
    }
    END {
      for (n = NR; n > 0; n--) {
        m = id[n]; p = up[n]; ours = cover[m]
        if (!ours && (p in point) && dev[m] == dev[p] && in_project(plain(point[m]))) {
          base = root[p] == "/" ? "" : root[p]
          at = point[p] == "/" ? "" : point[p]
          ours = point[m] == point[p] ? root[m] == root[p] : index(point[m], at "/") == 1 && root[m] == base substr(point[m], length(at) + 1)
        }
        if (ours) print plain(point[m])
      }
    }
  ' /proc/self/mountinfo
}

# Lazy, because the agent may be working in a pinned folder. A mount that is hidden
# under another one comes free in a later round.
uncover_all() {
  while :; do
    left=$(our_mounts)
    [ -n "$left" ] || return 0
    printf '%s\n' "$left" | {
      removed=1
      while IFS= read -r path; do
        umount -l "$path" 2>/dev/null && removed=0
      done
      exit "$removed"
    } || { printf 'Could not unmount:\n%s\n' "$left" >&2; return 1; }
  done
}

# Read a .git file, also when it is covered: a bind of its folder in a private mount
# namespace shows what is under the cover. A NUL byte becomes \001, which link_ok refuses.
read_link() {
  unshare -m sh -c '
    mount --bind "$1" /mnt && [ -f "/mnt/$2" ] && [ ! -L "/mnt/$2" ] &&
      [ "$(stat -c %s "/mnt/$2")" -le 4096 ] && tr "\000" "\001" < "/mnt/$2"
  ' sh "${1%/*}" "${1##*/}"
}

# Git writes "gitdir: ", one ../ for each folder up to the project, and a path in .git.
# Linked worktrees can have a full path instead. Anything else is refused, so that
# symlinks and ".." cannot lead out of the project's own .git.
link_ok() { # source target path
  text=$(read_link "$3") || return 1
  case "$text" in
    *[[:cntrl:]]*) return 1 ;;
    "gitdir: "*) link=${text#"gitdir: "} ;;
    *) return 1 ;;
  esac
  up=$(parents "$2" "$3" | while IFS= read -r dir; do printf '../'; done)
  for base in "$up" "$1/" "$2/"; do
    case "$link" in
      "$base.git/"?*)
        case "/${link#"$base.git/"}/" in */../*) return 1 ;; esac
        return 0
        ;;
    esac
  done
  return 1
}

yes_no() {
  if "$@"; then echo yes; else echo no; fi
}

line() {
  printf '%s\t%s\t%s\t%s\t%s\n' "$@"
}

# macOS ignores case, so .GIT counts too.
scan_nested() { # source target
  odd="*[$TAB
]*"
  find "$2" -ignore_readdir_race -iname .git -prune -path "$odd" -print0 |
    tr '\n\t\000' '??\n' | while IFS= read -r path; do
      line badname no no "$2" "$path"
    done
  found=$(find "$2" -ignore_readdir_race -iname .git -prune ! -path "$odd" -print) ||
    line unreadable no no "$2" "$2"
  [ -n "$found" ] || return 0
  printf '%s\n' "$found" | while IFS= read -r path; do
    [ "${path%/*}" != "$2" ] || continue # the project's own .git
    # A project mounted inside this one is scanned by itself.
    printf '%s\n' "$input" | while IFS=$TAB read -r _ other; do
      case "$other" in "$2"/*) case "$path" in "$other"/*) exit 1 ;; esac ;; esac
    done || continue
    if [ -L "$path" ]; then kind=other
    elif [ -d "$path" ]; then kind=dir
    elif [ ! -f "$path" ]; then kind=other
    elif link_ok "$1" "$2" "$path"; then kind=file
    else kind=foreign
    fi
    line "$kind" "$(yes_no covered "$path")" "$(yes_no all_pinned "$2" "$path")" "$2" "$path"
  done
}

failed=0
case "${1:-}" in
  start)
    while IFS= read -r target; do
      git="$target/.git"
      if ! from_mac "$target"; then
        printf '%s is not mounted from the Mac. Skipped.\n' "$target"
        continue
      fi
      covered_dir "$git" && continue
      if [ -L "$git" ] || [ ! -d "$git" ]; then
        printf '%s is missing or not a directory.\n' "$git" >&2
        failed=1
        continue
      fi
      cover_dir "$git" || failed=1
    done < "$CONF"
    if [ -e "$NESTED" ]; then
      while IFS=$TAB read -r kind target path; do
        from_mac "$target" || continue
        cover_nested "$target" "$path" || failed=1
      done < "$NESTED"
    fi
    ;;
  stop)
    uncover_all || failed=1
    # The first, hand-made version of the block used another source name.
    if [ -e "$CONF" ]; then
      while IFS= read -r target; do
        while covered_dir "$target/.git"; do
          umount "$target/.git" || { failed=1; break; }
        done
      done < "$CONF"
    fi
    ;;
  # Read "source <tab> project" lines. Print "state, covered, pinned, project, path".
  # Project states: local (not from the Mac), absent, no-git, or mac. With scan, also
  # one line for each other .git: file, dir, foreign (a file that points outside the
  # project's .git), other (a symlink or a special file), badname or unreadable.
  projects | scan)
    input=$(cat)
    printf '%s\n' "$input" | while IFS=$TAB read -r source target; do
      [ -n "$target" ] || continue
      git="$target/.git"
      if [ ! -d "$target" ]; then state=absent
      elif ! from_mac "$target"; then state=local
      elif [ -L "$git" ] || [ ! -d "$git" ]; then state=no-git
      else state=mac
      fi
      line "$state" "$(yes_no covered_dir "$git")" yes "$target" "$git"
      if [ "$1" = scan ] && [ "$state" = mac ]; then
        scan_nested "$source" "$target"
      fi
    done
    ;;
  *)
    echo "Usage: $0 start|stop" >&2
    exit 2
    ;;
esac
exit "$failed"
HELPER
}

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

# Usage: git_look projects|scan. See the helper for the output.
git_look() {
  if [ "$AUTO_MOUNT" = 1 ]; then
    printf '%s\n' "$MOUNTS" | orb -m "$SANDBOX" -u root sh -c "$(git_helper)" "$GIT_BLOCK" "$1"
  fi
}

# The nested .git paths that the installed block covers. Older versions have no list.
git_nested_list() {
  orb -m "$SANDBOX" -u root sh -c 'if [ -e "$1" ]; then cat "$1"; fi' sh "/etc/$GIT_BLOCK.nested" </dev/null
}

# Test as the agent, without writing: a failed block would expose the real .git.
# Reads paths and prints "<state><tab><path>".
git_agent_states() {
  orb -m "$SANDBOX" -u "$SANDBOX_USER" sh -c '
    while IFS= read -r git; do
      if [ -r "$git" ] || [ -w "$git" ] || [ -x "$git" ]; then state=open
      elif [ -d "$git" ] && ls -A "$git" >/dev/null 2>&1; then state=open
      elif [ -f "$git" ] && cat "$git" >/dev/null 2>&1; then state=open
      elif [ -d "$git" ] || [ -f "$git" ]; then state=blocked
      else state=missing
      fi
      printf "%s\t%s\n" "$state" "$git"
    done
  '
}

# Usage: git_all_blocked <scan> <nested list>. Succeeds only if every .git is on the
# list and covered, its parent folders are pinned, and the agent cannot open it.
git_all_blocked() {
  tab=$(printf '\t')
  states=$(printf '%s\n' "$1" | cut -f 5 | git_agent_states) || states=""
  blocked=0
  while IFS=$tab read -r state covered pinned project path; do
    problem=""
    case "$state" in
      "" | absent | local) continue ;;
      mac) ;;
      no-git) problem="it is missing or is not a folder" ;;
      badname) problem="its path contains a tab or a newline" ;;
      unreadable) problem="some folders in it could not be searched" ;;
      *)
        if ! printf '%s\n' "$2" | cut -f 3 | grep -qxF -- "$path"; then
          problem="it is new since you last ran block. If you did not create it, delete it on your Mac and do not run Git there"
        elif [ "$state" = foreign ]; then
          problem="it does not point inside $project/.git, so it may have been tampered with"
        elif ! printf '%s\n' "$2" | grep -qxF -- "$state$tab$project$tab$path"; then
          problem="it changed between a file and a folder, so it may have been tampered with"
        fi
        ;;
    esac
    if [ -n "$problem" ]; then :
    elif [ "$covered" != yes ]; then problem="it has no cover"
    elif [ "$pinned" != yes ]; then problem="its parent folders can be renamed"
    elif ! printf '%s\n' "$states" | grep -qxF -- "blocked$tab$path"; then problem="the agent can open it"
    fi
    if [ -n "$problem" ]; then
      printf 'NOT BLOCKED %s: %s.\n' "$path" "$problem" >&2
      blocked=1
    else
      printf 'blocked %s\n' "$path"
    fi
  done <<EOF
$1
EOF
  while IFS=$tab read -r _ project path; do
    [ -n "$path" ] || continue
    printf '%s\n' "$1" | cut -f 1,4 | grep -qxF -- "mac$tab$project" || continue
    printf '%s\n' "$1" | cut -f 5 | grep -qxF -- "$path" && continue
    printf 'MISSING %s: it was covered before. If you removed it on your Mac, run block again.\n' "$path" >&2
    blocked=1
  done <<EOF
$2
EOF
  return "$blocked"
}

# Arguments: projects, nested list. Writes only new files and renames them, so the
# block that is already installed keeps working. The old ones are kept for a rollback.
# On a first install nothing makes SSH depend on the service yet.
install_git_block() {
  {
    printf '%s\n' "$1" | sed 's/^/project:/'
    [ -z "$2" ] || printf '%s\n' "$2" | sed 's/^/nested:/'
  } | orb -m "$SANDBOX" -u root sh -c '
    set -eu
    name=hermes-sandbox-git-block
    conf=/etc/$name.conf nested=/etc/$name.nested empty=/etc/$name.empty helper=/usr/local/sbin/$name
    input=$(cat)
    for file in "$conf" "$nested" "$helper"; do
      rm -f "$file.old"
      [ ! -e "$file" ] || cp -p "$file" "$file.old"
    done
    # Covers in use are this same file, so never replace it.
    [ -f "$empty" ] || : > "$empty"
    chown root:root "$empty"
    chmod 000 "$empty"
    printf "%s\n" "$input" | sed -n "s/^nested://p" > "$nested.new"
    printf "%s\n" "$1" > "$helper.new"
    printf "%s\n" "$input" | sed -n "s/^project://p" > "$conf.new"
    chmod 755 "$helper.new"
    mv -f "$nested.new" "$nested"
    mv -f "$helper.new" "$helper"
    mv -f "$conf.new" "$conf"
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
    # The service may have been running already, with an older list.
    "$helper" start
  ' sh "$(git_helper)"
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
    rm -f "/etc/$name.conf.old" "/etc/$name.nested.old" "/usr/local/sbin/$name.old"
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
    sh -c "$1" "$name" stop || failed=1
    rm -f "/etc/systemd/system/$name.service" "/etc/systemd/system/$old" || failed=1
    for file in "/etc/$name.conf" "/etc/$name.nested" "/etc/$name.empty" "/usr/local/sbin/$name"; do
      rm -f "$file" "$file.old" "$file.new" || failed=1
    done
    systemctl daemon-reload || failed=1
    systemctl reset-failed "$name.service" "$old" ssh.service ssh.socket 2>/dev/null
    if systemctl cat ssh.service >/dev/null 2>&1; then
      systemctl start ssh.service || failed=1
    fi
    exit "$failed"
  ' sh "$(git_helper)" </dev/null
}

# Put back the version from before a failed update. New covers stay, which is harmless.
restore_git_block() {
  orb -m "$SANDBOX" -u root sh -c '
    name=hermes-sandbox-git-block
    failed=0
    for file in "/etc/$name.conf" "/etc/$name.nested" "/usr/local/sbin/$name"; do
      rm -f "$file.new"
      if [ -e "$file.old" ]; then mv -f "$file.old" "$file" || failed=1
      elif [ "$file" = "/etc/$name.nested" ]; then rm -f "$file" || failed=1
      fi
    done
    exit "$failed"
  ' </dev/null
}

# Usage: abort_git_block <had a block before: 0|1> <message>
abort_git_block() {
  if [ "$1" = 1 ]; then
    echo "$2 Going back to the block that was there before." >&2
    restore_git_block ||
      die "Could not restore it completely. Before you restart $SANDBOX, run: pnpm hermes:sandbox:git:unblock $AGENT$shared_args"
    die "The block in $SANDBOX was NOT updated. Nothing was uncovered. Check it with: pnpm hermes:sandbox:git:check $AGENT$shared_args"
  fi
  echo "$2 Removing the block again." >&2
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
  found=$(git_look scan) || return 1
  listed=$(git_nested_list) || return 1
  printf '%s\n' "$found" | awk -F '\t' '
    $1 == "local" || $1 == "absent" { print $4 " is not mounted from your Mac, so it is not blocked" }'
  if ! printf '%s\n' "$found" | grep -Eq '^(mac|no-git)'; then
    echo "No project in $SANDBOX is mounted from your Mac." >&2
    return 1
  fi
  git_all_blocked "$found" "$listed" || result=1
  return "$result"
}

# The block fails at the next start if a listed project has no .git folder, and
# then SSH stays off. Catch that on the Mac before a restart. A missing submodule is
# only skipped, so it gets a warning.
check_git_before_restart() {
  git_block_installed || return 0
  listed=$(orb -m "$SANDBOX" -u root cat "/etc/$GIT_BLOCK.conf" </dev/null) || die "Could not read the .git block settings in $SANDBOX."
  nested=$(git_nested_list) || die "Could not read the .git block settings in $SANDBOX."
  while IFS=$(printf '\t') read -r source target; do
    [ -n "$source" ] || continue
    printf '%s\n' "$listed" | grep -qxF -- "$target" || continue
    if [ -L "$source/.git" ] || [ ! -d "$source/.git" ]; then
      die "$source has no .git folder, so the .git block would keep SSH off after a restart. Restore it, or run: pnpm hermes:sandbox:git:unblock $AGENT$shared_args"
    fi
    while IFS=$(printf '\t') read -r _ project path; do
      [ "$project" = "$target" ] || continue
      [ -e "$source${path#"$target"}" ] ||
        printf 'WARNING: %s is gone, so the .git block will skip it.\n' "$source${path#"$target"}" >&2
    done <<NESTED
$nested
NESTED
  done <<EOF
$MOUNTS
EOF
}

check_git_after_restart() {
  git_block_installed || return 0
  # A profile sandbox or --no-mount has no projects to check.
  [ -n "$(git_targets)" ] || return 0
  check_git_block ||
    die "$SANDBOX restarted, but the .git block does not cover everything. Look into the lines above, then run: pnpm hermes:sandbox:git:block $AGENT$shared_args"
}

# The address of the Agent Vault proxy. See docs/Hermes Agent/Agent Vault.md.
# The locked firewall also blocks DNS, so fall back to the address in its rules.
vault_ip() {
  ip=$(orb -m "$SANDBOX" -u root getent ahostsv4 docker.orb.internal </dev/null | awk 'NR==1 {print $1}')
  if [ -z "$ip" ]; then
    ip=$(orb -m "$SANDBOX" -u root sed -n 's/^ *ip daddr \([0-9.]*\) tcp dport 17323 accept$/\1/p' /etc/hermes-sandbox.nft </dev/null) || ip=""
  fi
  [ -n "$ip" ] || die "$SANDBOX cannot find docker.orb.internal, so the address of the proxy is unknown."
  printf '%s\n' "$ip"
}

# The repository goes into commands in the sandbox, so allow only GitHub's characters.
require_repo() {
  case "$REPO" in
    */*/* | /* | */ | *[!A-Za-z0-9._/-]*) die "Give the repository as owner/name, such as jhexperiment/jh-ai." ;;
    */*) ;;
    *) die "Add the repository as owner/name, such as jhexperiment/jh-ai." ;;
  esac
}

# Agents connect over SSH, which starts later than the commands that orb runs.
wait_ssh() {
  sandbox_root 'systemctl cat ssh.service' || return 0
  tries=0
  until sandbox_root 'systemctl is-active ssh.service || systemctl is-active ssh.socket'; do
    tries=$((tries + 1))
    [ "$tries" -lt 30 ] || die "$SANDBOX is running, but SSH did not start. See Troubleshooting in docs/Hermes Agent/Installation.md."
    sleep 1
  done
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
  restart)
    if machine_exists && machine_running; then
      # Do not wait here: a sandbox that hangs is a reason to restart it.
      if sandbox_root true; then
        check_git_before_restart
      else
        echo "WARNING: $SANDBOX does not respond, so the .git block was not checked before the restart." >&2
      fi
      orb restart "$SANDBOX"
    else
      require_machine
    fi
    wait_machine
    check_git_after_restart
    wait_ssh
    echo "Sandbox $SANDBOX is ready."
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
    if git_block_installed && git_look projects | grep -q "^mac"; then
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
    found=$(git_look scan) || die "Could not read the projects in $SANDBOX. Nothing was changed."
    had_block=0
    listed=""
    if git_block_installed; then
      had_block=1
      listed=$(git_nested_list) || die "Could not read the .git block settings in $SANDBOX. Nothing was changed."
    fi
    projects=""
    nested=""
    new_repos=""
    refused=0
    refuse() {
      printf 'Cannot block %s: %s.\n' "$1" "$2" >&2
      refused=1
    }
    while IFS=$(printf '\t') read -r state _ _ project path; do
      entry=$(printf '%s\t%s\t%s' "$state" "$project" "$path")
      case "$state" in
        mac) projects="$projects$project
" ;;
        file | dir)
          nested="$nested$entry
"
          if [ "$state" = dir ] && ! printf '%s\n' "$listed" | grep -qxF -- "$entry"; then
            new_repos="$new_repos  $path
"
          fi
          ;;
        no-git) refuse "$path" "it is missing or is not a folder" ;;
        foreign) refuse "$path" "it does not point inside $project/.git. An agent may have changed it. Compare it with the original on your Mac" ;;
        other) refuse "$path" "it is a symlink or a special file" ;;
        badname) refuse "$path" "its path contains a tab or a newline" ;;
        unreadable) refuse "$path" "some folders in it could not be searched" ;;
        *) echo "Skipping $project: it is not mounted from your Mac." ;;
      esac
    done <<EOF
$found
EOF
    [ "$refused" = 0 ] || die "Nothing was changed."
    projects=${projects%?}
    nested=${nested%?}
    [ -n "$projects" ] || die "No project in $SANDBOX is mounted from your Mac. A clone needs its own .git, so there is nothing to block. Nothing was changed."
    install_git_block "$projects" "$nested" || abort_git_block "$had_block" "Installing the .git block failed."
    found=$(git_look scan) || abort_git_block "$had_block" "The .git block could not be checked."
    git_all_blocked "$found" "$nested" || abort_git_block "$had_block" "Not every .git is blocked."
    enable_git_block || abort_git_block "$had_block" "SSH could not be made to wait for the .git block."
    echo "The .git block is on in $SANDBOX. Git does not work there for these projects."
    if [ -n "$new_repos" ]; then
      echo
      echo "WARNING: these are separate repositories, and they were not blocked before:"
      printf '%s' "$new_repos"
      echo "If you did not create one of them, do not run Git or open an editor there. Delete it on your Mac."
      echo
    fi
    echo "Programs that were already running may still have .git open. Restart once to end them. This also checks the block:"
    echo "  pnpm hermes:sandbox:restart $AGENT$shared_args"
    ;;
  git-check)
    require_git_targets
    require_machine
    wait_machine
    check_git_block || die "The .git block in $SANDBOX is NOT fully working. Look into the lines above, then run: pnpm hermes:sandbox:git:block $AGENT$shared_args"
    echo "The .git block in $SANDBOX works, and SSH does not start without it."
    ;;
  git-unblock)
    require_machine
    wait_machine
    remove_git_block || die "Could not remove the .git block completely. Run: pnpm hermes:sandbox:restart $AGENT$shared_args, then run this again."
    echo "Removed the .git block from $SANDBOX. The agent can change .git in mounted projects again."
    ;;
  vault-ip)
    require_machine
    wait_machine
    vault_ip
    ;;
  vault-packages)
    require_machine
    wait_machine
    orb -m "$SANDBOX" -u root sh -c 'apt-get update && apt-get install -y git curl' </dev/null ||
      die "Could not install the packages in $SANDBOX. If its firewall is locked, see Install packages with apt in docs/Hermes Agent/Agent Vault.md."
    echo "Installed git and curl in $SANDBOX"
    ;;
  vault-cert)
    [ -f "$CA_FILE" ] || die "No certificate at $CA_FILE. Save it as in step 4 of docs/Hermes Agent/Agent Vault.md, or pass --ca <file>."
    # Match the whole line, because the proxy's JSON response also contains this text.
    tr -d '\r' <"$CA_FILE" | grep -qx -- '-----BEGIN CERTIFICATE-----' ||
      die "$CA_FILE is not a PEM certificate. Save it as in step 4 of docs/Hermes Agent/Agent Vault.md."
    if grep -q 'PRIVATE KEY' "$CA_FILE"; then
      die "$CA_FILE contains a private key. Nothing was copied."
    fi
    require_machine
    wait_machine
    orb -m "$SANDBOX" -u root sh -c 'mkdir -p /etc/agent-vault && cat > /etc/agent-vault/ca.pem && chmod 644 /etc/agent-vault/ca.pem' <"$CA_FILE"
    echo "Copied $CA_FILE to /etc/agent-vault/ca.pem in $SANDBOX"
    ;;
  vault-token)
    [ -t 0 ] || die "Run this in a terminal, so you can paste the token."
    require_machine
    wait_machine
    sandbox_root 'test -s /etc/agent-vault/ca.pem' ||
      die "$SANDBOX has no proxy certificate yet. Run: pnpm hermes:sandbox:vault:cert $AGENT$shared_args"
    proxy_ip=$(vault_ip) || exit 1
    trap 'stty echo' EXIT
    trap 'exit 1' HUP INT TERM
    printf 'Session token: '
    stty -echo
    IFS= read -r token
    stty echo
    echo
    case "$token" in
      "" | *[[:space:]]*) die "The token is empty or contains a space. Nothing was changed." ;;
    esac
    printf %s "$token" | orb -m "$SANDBOX" -u root sh -c '
      set -eu
      token=$(cat)
      [ -n "$token" ] || { echo "No token given" >&2; exit 1; }
      proxy="http://x-agent-vault:$token@$1:17323"
      ca=/etc/agent-vault/ca.pem
      sed -i "/^# agent-vault start/,/^# agent-vault end/d" /etc/environment
      {
        echo "# agent-vault start"
        for name in HTTPS_PROXY HTTP_PROXY https_proxy http_proxy; do echo "$name=$proxy"; done
        for name in SSL_CERT_FILE GIT_SSL_CAINFO CURL_CA_BUNDLE REQUESTS_CA_BUNDLE NODE_EXTRA_CA_CERTS; do echo "$name=$ca"; done
        echo "NO_PROXY=localhost,127.0.0.1"
        echo "NODE_USE_ENV_PROXY=1"
        echo "# agent-vault end"
      } >> /etc/environment
    ' sh "$proxy_ip"
    echo "Saved the session token and proxy settings in $SANDBOX."
    echo "Until the firewall is locked, $SANDBOX cannot reach the proxy. If it is not locked yet, run: pnpm hermes:sandbox:vault:lock $AGENT$shared_args"
    ;;
  vault-lock)
    require_machine
    wait_machine
    sandbox_root 'test -s /etc/agent-vault/ca.pem && grep -q "^# agent-vault start" /etc/environment' ||
      die "$SANDBOX has no proxy settings yet. Run hermes:sandbox:vault:cert and hermes:sandbox:vault:token first."
    sandbox_root 'systemctl is-enabled hermes-sandbox-firewall.service' ||
      die "$SANDBOX has no firewall yet. Run: pnpm hermes:sandbox:firewall $AGENT$shared_args"
    check_git_before_restart
    proxy_ip=$(vault_ip) || exit 1
    orb -m "$SANDBOX" -u root sh -c 'cat > /etc/hermes-sandbox.nft.new && nft -c -f /etc/hermes-sandbox.nft.new && mv /etc/hermes-sandbox.nft.new /etc/hermes-sandbox.nft' <<EOF
table inet hermes_sandbox
delete table inet hermes_sandbox
table inet hermes_sandbox {
  chain output {
    type filter hook output priority 0; policy drop;
    oifname "lo" accept
    ct state established,related accept
    icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
    udp dport 67 accept
    ip daddr $proxy_ip tcp dport 17323 accept
    reject
  }
}
EOF
    orb restart "$SANDBOX"
    wait_machine
    check_git_after_restart
    wait_ssh
    sandbox_root 'nft list chain inet hermes_sandbox output | grep -q "policy drop"' ||
      die "The locked firewall did not load in $SANDBOX."
    sh "$ROOT/scripts/hermes-agent.sh" restart "$AGENT"
    echo "Locked $SANDBOX. It can open connections only to the proxy at $proxy_ip."
    echo "Next: pnpm hermes:sandbox:vault:test $AGENT <owner>/<repo>$shared_args"
    ;;
  vault-test)
    require_repo
    require_machine
    wait_machine
    connection_ok || die "SSH test failed for $SANDBOX_USER@$SANDBOX.orb.local."
    ssh_sandbox 'command -v curl && command -v git' >/dev/null ||
      die "curl or git is missing in $SANDBOX. See Install packages with apt in docs/Hermes Agent/Agent Vault.md."
    failed=0
    report() {
      if [ "$1" = 0 ]; then
        echo "OK      $2"
      else
        echo "FAILED  $2"
        printf '%s\n' "$3" | sed 's/^/        /'
        failed=1
      fi
    }
    result=0
    output=$(ssh_sandbox "curl -sS -m 20 -o /dev/null -w '%{http_code}' https://api.github.com/repos/$REPO" 2>&1) || result=1
    [ "$output" = 200 ] || result=1
    report "$result" "GitHub API reads $REPO" "$output"
    result=0
    output=$(ssh_sandbox "GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote https://github.com/$REPO.git HEAD" 2>&1) || result=1
    report "$result" "Git reads $REPO" "$output"
    # curl fails here on purpose, so only the headers count.
    result=0
    output=$(ssh_sandbox 'curl -sS -m 20 -D - -o /dev/null https://example.com' 2>&1) || true
    printf '%s\n' "$output" | grep -qi '^x-agent-vault-decision: *blocked' || result=1
    report "$result" "The proxy refuses example.com" "$output"
    result=0
    output=$(ssh_sandbox 'if timeout 5 bash -c "</dev/tcp/1.1.1.1/443" 2>/dev/null; then echo open; else echo blocked; fi' 2>&1) || result=1
    [ "$output" = blocked ] || result=1
    report "$result" "The firewall blocks direct access" "$output"
    [ "$failed" = 0 ] || die "Some checks failed. See If something fails in docs/Hermes Agent/Agent Vault.md, and: pnpm infisical:proxy:logs"
    echo "All checks passed."
    ;;
  vault-test-push)
    require_repo
    [ -t 0 ] || die "Run this in a terminal, because it asks before it pushes."
    require_machine
    wait_machine
    connection_ok || die "SSH test failed for $SANDBOX_USER@$SANDBOX.orb.local."
    echo "This pushes an empty commit to a test branch in $REPO, then tries two pushes that the rulesets should refuse."
    echo "If the ruleset for main does not work, the empty commit ends up on main."
    printf 'Type %s to continue: ' "$REPO"
    read -r answer
    [ "$answer" = "$REPO" ] || die "Nothing was pushed."
    ssh_sandbox "REPO='$REPO'; "'
      export GIT_TERMINAL_PROMPT=0
      id=agent-vault-test-$(date +%s)
      dir=$(mktemp -d) || exit 1
      trap "rm -rf \"$dir\"" EXIT
      git clone -q --depth 1 "https://github.com/$REPO.git" "$dir/repo" && cd "$dir/repo" || exit 1
      git -c user.name="Hermes test" -c user.email=hermes@localhost commit -q --allow-empty -m "Test Agent Vault" || exit 1
      if ! git push -q origin "HEAD:refs/heads/hermes/$id"; then
        echo "FAILED  Push to hermes/$id. A read-only token cannot push."
        exit 1
      fi
      echo "OK      Push to hermes/$id"
      result=0
      refused() {
        if out=$(git push origin "HEAD:refs/heads/$1" 2>&1); then
          echo "FAILED  GitHub accepted a push to $1. Fix the ruleset before agents use this repository."
          result=1
          return 1
        elif printf "%s\n" "$out" | grep -qi "GH013\|rule violations"; then
          echo "OK      The ruleset refuses a push to $1"
        else
          echo "FAILED  The push to $1 failed, but not clearly because of a ruleset:"
          printf "%s\n" "$out"
          result=1
          return 2
        fi
      }
      # Try main only if the other ruleset works.
      refused "$id"
      case $? in
        0)
          refused main
          [ $? -ne 1 ] || echo "The empty test commit is now on main."
          ;;
        1)
          git push -q origin ":refs/heads/$id" || echo "Delete the branch $id on GitHub."
          echo "Skipped the push to main."
          ;;
        *) echo "Skipped the push to main." ;;
      esac
      git push -q origin ":refs/heads/hermes/$id" || echo "Delete the branch hermes/$id on GitHub."
      exit "$result"
    ' || die "The push test failed."
    echo "All push checks passed, and the test branch was deleted."
    ;;
  *)
    die "Unknown Hermes sandbox command: ${cmd:-<empty>}"
    ;;
esac
