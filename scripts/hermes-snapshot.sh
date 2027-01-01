#!/bin/sh
# Copy this repo to /home/agent/reviews/<card>/<label>, so hermes-reviewer can see
# what a card changed while .git is blocked. Runs in hermes-sandbox, not on the Mac.
# See docs/Hermes Agent/Engineer.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
REVIEWS=${HERMES_REVIEWS_DIR:-/home/agent/reviews}

die() {
  echo "$1" >&2
  exit 1
}

[ $# -eq 2 ] || die "Usage: sh scripts/hermes-snapshot.sh <card-id> <label>"
for name in "$1" "$2"; do
  case "$name" in
    "" | [!A-Za-z0-9]* | *[!A-Za-z0-9_-]*) die "Use letters, digits, '-' and '_' in the card ID and label." ;;
  esac
done

umask 077
mkdir -p "$REVIEWS/$1"
DEST="$REVIEWS/$1/$2"
# Never replace a snapshot: "before" must stay the state before the first change.
[ ! -e "$DEST" ] || die "$DEST already exists. Nothing was changed."

# The archive is a file, not a pipe, so that a tar error stops the script. The
# final name appears only once the copy is complete.
WORK=$(mktemp -d "$REVIEWS/$1/.partial.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
trap 'exit 130' INT TERM
tar -C "$ROOT" --exclude=.git --exclude=node_modules --exclude=./packages/openclaw \
  -cf "$WORK/repo.tar" .
mkdir "$WORK/repo"
tar -C "$WORK/repo" -xf "$WORK/repo.tar"
mv "$WORK/repo" "$DEST"
echo "Saved $DEST"
