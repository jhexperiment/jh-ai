#!/bin/sh
# Create an ordinary OrbStack VM from vms/<name>.yml. See docs/Hermes Agent/Installation.md.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)

die() {
  echo "$1" >&2
  exit 1
}

. "$ROOT/scripts/vm-config.sh"

cmd="${1:-}"
[ $# -eq 0 ] || shift
if [ "${1:-}" = "--" ]; then
  shift
fi
[ "$cmd" = create ] && [ $# -eq 1 ] || die "Usage: pnpm vm:create <name>"
NAME=$1

case "$NAME" in
  hermes-sandbox*) die "$NAME is a Hermes sandbox name. Use: pnpm hermes:sandbox:create <agent>" ;;
  "" | [!a-z0-9]* | *[!a-z0-9-]* | *-) die "VM names use lowercase letters, digits and '-', and start and end with a letter or digit." ;;
esac
[ "${#NAME}" -le 63 ] || die "VM names are at most 63 characters."
[ -f "$ROOT/vms/$NAME.yml" ] || die "Missing vms/$NAME.yml. Create it first."

command -v orb >/dev/null 2>&1 || die "OrbStack is required. Install it, then retry."
machines=$(orb list -q) || die "Could not list OrbStack machines."
if printf '%s\n' "$machines" | grep -qx -- "$NAME"; then
  die "VM $NAME already exists. Editing vms/$NAME.yml does not change it."
fi

load_vm_config "$NAME" vm
set -- orb create
[ "$VM_ISOLATED" = 0 ] || set -- "$@" --isolated
[ -z "$VM_MEMORY" ] || set -- "$@" --memory "$VM_MEMORY"
[ -z "$VM_CPUS" ] || set -- "$@" --cpus "$VM_CPUS"
[ -z "$VM_DISK" ] || set -- "$@" --disk "$VM_DISK"
[ -z "$VM_USER_DATA" ] || set -- "$@" -c "$VM_USER_DATA"
"$@" "$VM_DISTRO" "$NAME"

if [ -n "$VM_USER_DATA" ]; then
  tries=0
  until orb -m "$NAME" -u root true >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || die "VM $NAME did not become ready."
    sleep 1
  done
  wait_cloud_init "$NAME" "orb delete $NAME"
fi
echo "Created VM $NAME. Open a shell with: orb -m $NAME"
