#!/bin/sh
# Back up a Hermes agent, or export a profile's configuration to a Git repo.
# See docs/Hermes Agent/Backup.md.
set -eu
umask 077

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
COMPOSE_FILE="$ROOT/docker/hermes/docker-compose.yml"
CLEANER="$ROOT/scripts/hermes-profile-export.py"
CONTAINER_PYTHON=/opt/hermes/.venv/bin/python3

die() {
  echo "$1" >&2
  exit 1
}

usage() {
  case "$cmd" in
    backup) die "Usage: pnpm hermes:backup <agent> [output-dir] [--routines-paused]" ;;
    export) die "Usage: pnpm hermes:profile:export <agent> <repo-path> [-p profile]" ;;
    *) die "Usage: scripts/hermes-backup.sh <backup|export> <agent> [args]" ;;
  esac
}

cmd="${1:-}"
[ $# -eq 0 ] || shift
case "$cmd" in
  backup | export) ;;
  *) usage ;;
esac

AGENT=""
TARGET=""
PROFILE=""
PAUSED=0
while [ $# -gt 0 ]; do
  case "$1" in
    --) ;;
    -p)
      [ "$cmd" = export ] ||
        die "A backup always covers the whole agent with all its profiles, so -p does not apply."
      [ $# -ge 2 ] && [ -n "$2" ] || die "-p needs a profile name."
      PROFILE=$2
      shift
      ;;
    --routines-paused)
      [ "$cmd" = backup ] || die "--routines-paused only applies to a backup."
      PAUSED=1
      ;;
    -*) die "Unknown option: $1" ;;
    *)
      if [ -z "$AGENT" ]; then
        AGENT=$1
      elif [ -z "$TARGET" ]; then
        TARGET=$1
      else
        die "Unexpected argument: $1"
      fi
      ;;
  esac
  shift
done
[ -n "$AGENT" ] || usage
[ "$cmd" = backup ] || [ -n "$TARGET" ] || usage
PROFILE="${PROFILE:-default}"

valid_name() {
  case "$1" in
    [!a-z0-9]* | *[!a-z0-9_-]*) die "Names use lowercase letters, digits, '-' and '_'." ;;
  esac
  [ "${#1}" -le 64 ] || die "Names are at most 64 characters."
}

[ "$AGENT" != default ] || die "'default' is reserved. Use 'hermes' for the original install."
valid_name "$AGENT"
valid_name "$PROFILE"

if [ "$cmd" = backup ]; then
  command -v age >/dev/null 2>&1 || die "age is required to encrypt the backup. Install it with: brew install age"
  RECIPIENT="${HERMES_BACKUP_AGE_RECIPIENT:-}"
  case "$RECIPIENT" in
    "")
      (: </dev/tty) 2>/dev/null ||
        die "There is no terminal to ask for a passphrase. Set HERMES_BACKUP_AGE_RECIPIENT to an age public key."
      ;;
    age1*)
      age -r "$RECIPIENT" </dev/null >/dev/null 2>&1 ||
        die "HERMES_BACKUP_AGE_RECIPIENT is not a valid age public key."
      ;;
    *) die "HERMES_BACKUP_AGE_RECIPIENT must be an age public key, which starts with age1." ;;
  esac
else
  command -v git >/dev/null 2>&1 || die "git is required."
fi
command -v docker >/dev/null 2>&1 || die "docker is required."

# Line 1 is the agent's container. The rest are the Mac folders that agents can see.
config=$(docker compose -f "$COMPOSE_FILE" config --format json) ||
  die "Could not read docker/hermes/docker-compose.yml."
settings=$(printf '%s' "$config" | python3 -c '
import json, sys
services = json.load(sys.stdin)["services"]
if sys.argv[1] not in services:
    sys.exit(3)
name = services[sys.argv[1]].get("container_name")
if not name:
    sys.exit(4)
print(name)
for svc in services.values():
    for vol in svc.get("volumes", []):
        if vol.get("type") == "bind":
            print(vol["source"])
' "$AGENT") || {
  case $? in
    3) die "No '$AGENT' service in docker/hermes/docker-compose.yml. To list agents, run: pnpm hermes:agent:list" ;;
    4) die "Service '$AGENT' needs a container_name." ;;
    *) die "Could not read docker/hermes/docker-compose.yml." ;;
  esac
}
NAME=$(printf '%s\n' "$settings" | sed -n 1p)
AGENT_FOLDERS=$(printf '%s\n' "$settings" | sed 1d)

docker ps --format '{{.Names}}' | grep -qx -- "$NAME" ||
  die "Container $NAME is not running. Start it with: pnpm hermes:agent:start $AGENT"

# pnpm runs scripts from the repo root, so resolve against the caller's directory.
absolute() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "${INIT_CWD:-$PWD}/$1" ;;
  esac
}

# Agents can change files in the folders they see. Comparing the folders themselves
# also catches symlinks and a different case, which macOS treats as the same path.
require_private() {
  printf '%s\n%s\n' "$ROOT" "$AGENT_FOLDERS" | python3 -c '
import os, sys
folders = [f for f in sys.stdin.read().splitlines() if f and os.path.exists(f)]
path = os.path.realpath(sys.argv[1])
while True:
    if os.path.exists(path):
        for folder in folders:
            if os.path.samefile(path, folder):
                sys.exit("%s is inside %s, which is this repo or a folder an agent can see. Choose another folder." % (sys.argv[1], folder))
    if path == os.path.dirname(path):
        break
    path = os.path.dirname(path)
' "$1" || exit 1
}

in_container() {
  docker exec -u hermes "$NAME" "$@"
}

REMOTE_TMP=""
PARTIAL=""
WORK=""
SWAP=""
REPLACING=0
TTY_STATE=""

# Also runs on failure and Ctrl-C.
cleanup() {
  status=$?
  trap '' INT TERM HUP
  trap - EXIT
  if [ -n "$TTY_STATE" ]; then
    stty "$TTY_STATE" </dev/tty 2>/dev/null || true
  fi
  # Ctrl-C stops `docker exec` but not the backup it started, so stop that first.
  if [ -n "$REMOTE_TMP" ]; then
    in_container sh -c '
      if pid=$(cat "$1/pid" 2>/dev/null); then
        kill "$pid" 2>/dev/null || true
        tries=0
        while kill -0 "$pid" 2>/dev/null; do
          tries=$((tries + 1))
          [ "$tries" -lt 10 ] || kill -9 "$pid" 2>/dev/null || true
          [ "$tries" -lt 12 ] || break
          sleep 1
        done
      fi
      rm -rf "$1"
      [ ! -e "$1" ]
    ' sh "$REMOTE_TMP" || {
      echo "WARNING: an unencrypted backup may still be in $NAME. Remove it with:" >&2
      echo "  docker exec $NAME rm -rf $REMOTE_TMP" >&2
      [ "$status" -ne 0 ] || status=1
    }
  fi
  [ -z "$PARTIAL" ] || rm -f "$PARTIAL" "$PARTIAL.failed"
  # Put the previous export back if the new one was not staged.
  if [ -n "$SWAP" ]; then
    if [ -e "$WORK/old" ]; then
      rm -rf "$SWAP"
      mv "$WORK/old" "$SWAP"
    elif [ "$REPLACING" = 0 ]; then
      rm -rf "$SWAP"
      rmdir "$(dirname "$SWAP")" 2>/dev/null || true
    fi
  fi
  [ -z "$WORK" ] || rm -rf "$WORK"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

case "$cmd" in
  backup)
    OUT=$(absolute "${TARGET:-$HOME/Backups/hermes}")
    require_private "$OUT"
    mkdir -p "$OUT" || die "Could not create $OUT."
    file="$OUT/$AGENT-$(date +%Y-%m-%d-%H%M%S).zip.age"
    [ ! -e "$file" ] || die "$file already exists."
    PARTIAL=$(mktemp "$OUT/.$AGENT.XXXXXX") || die "Could not write to $OUT."

    # The plain zip exists only in the container's own /tmp, never on the Mac.
    echo "Backing up $NAME. This can take a few minutes."
    REMOTE_TMP=$(in_container mktemp -d /tmp/hermes-backup.XXXXXXXX) || die "Could not create a temp folder in $NAME."
    set --
    [ "$PAUSED" = 0 ] || set -- --routines-paused
    in_container sh -c '
      set -eu
      umask 077
      dir=$1
      shift
      hermes backup -o "$dir/backup.zip" "$@" >"$dir/log" 2>&1 &
      pid=$!
      echo "$pid" >"$dir/pid"
      status=0
      wait "$pid" || status=$?
      rm -f "$dir/pid"
      if [ "$status" -ne 0 ]; then
        tail -n 20 "$dir/log" >&2
        exit "$status"
      fi
    ' sh "$REMOTE_TMP" "$@" || die "Hermes could not make a complete backup, so nothing was saved."

    if [ -n "$RECIPIENT" ]; then
      set -- -r "$RECIPIENT"
    else
      set -- -p
      TTY_STATE=$(stty -g </dev/tty 2>/dev/null) || TTY_STATE=""
    fi
    { in_container cat "$REMOTE_TMP/backup.zip" || : >"$PARTIAL.failed"; } | age "$@" >"$PARTIAL" ||
      die "age could not encrypt the backup, so nothing was saved."
    [ ! -e "$PARTIAL.failed" ] || die "Could not copy the backup out of $NAME, so nothing was saved."
    [ "$(head -c 18 "$PARTIAL")" = "age-encryption.org" ] || die "The encrypted file is not valid, so nothing was saved."
    chmod 600 "$PARTIAL"
    mv "$PARTIAL" "$file"
    PARTIAL=""
    echo "Saved $file"
    echo "It contains this agent's keys and chat history. Keep a copy off this Mac, and the age key or passphrase in your password manager."
    ;;
  export)
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
    REPO=$(absolute "$TARGET")
    [ -d "$REPO" ] || die "No folder at $REPO"
    top=$(git -C "$REPO" rev-parse --show-toplevel 2>/dev/null) ||
      die "$REPO is not a Git repo. Create one first (see docs/Hermes Agent/Backup.md)."
    [ "$REPO" -ef "$top" ] || die "$REPO is inside the Git repo $top. Pass the top folder of the repo."
    REPO=$top
    require_private "$REPO"
    SUB="$AGENT/$PROFILE"
    if [ -L "$REPO/$AGENT" ] || [ -L "$REPO/$SUB" ]; then
      die "$REPO/$SUB is a link. Replace it with a normal folder first."
    fi
    # The second status column is blank when the file matches what is staged or committed.
    edits=$(git -C "$REPO" status --porcelain --untracked-files=all -- "$SUB") || die "Could not read the status of $REPO."
    edits=$(printf '%s\n' "$edits" | grep -v -e '^. ' -e '/\.DS_Store$' -e '^$' || true)
    [ -z "$edits" ] || die "$REPO/$SUB has changes that this export would replace. Stage or discard them first:
$edits"

    # Work inside .git, so nothing half-finished shows up in the repo.
    WORK=$(mktemp -d "$(git -C "$REPO" rev-parse --absolute-git-dir)/hermes-export.XXXXXX") ||
      die "Could not write to $REPO."
    mkdir "$WORK/new"
    docker exec -i -u hermes "$NAME" "$CONTAINER_PYTHON" -I - build /opt/data "$PROFILE" <"$CLEANER" >"$WORK/export.tar" ||
      die "$REPO was not changed."
    tar -xf "$WORK/export.tar" -C "$WORK/new" || die "Could not unpack the export. $REPO was not changed."
    python3 "$CLEANER" check "$WORK/new" || die "$REPO was not changed."

    mkdir -p "$REPO/$AGENT"
    [ ! -e "$REPO/$SUB" ] || REPLACING=1
    SWAP="$REPO/$SUB"
    [ "$REPLACING" = 0 ] || mv "$SWAP" "$WORK/old"
    mv "$WORK/new" "$SWAP"
    # -f because a .gitignore inside a skill or plugin must not hide part of the export.
    git -C "$REPO" -c core.autocrlf=false add -A -f -- "$SUB" || die "Could not stage the export. The previous files were put back."
    SWAP=""

    if git -C "$REPO" diff --cached --quiet -- "$SUB"; then
      echo "No changes in $SUB since the last commit."
    else
      git -C "$REPO" diff --cached --shortstat -- "$SUB"
      echo "Staged $SUB in $REPO. Nothing was committed. Review it with:"
      echo "  git -C \"$REPO\" diff --cached -- $SUB"
    fi
    ;;
esac
