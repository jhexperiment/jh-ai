# Shared by hermes-sandbox.sh and vm.sh, which set ROOT and define die().
# Reads vms/_defaults.yml and vms/<name>.yml. See docs/Hermes Agent/Installation.md.

require_yq() {
  command -v yq >/dev/null 2>&1 || die "yq is required to read vms/*.yml. Run: brew install yq"
  case "$(yq --version 2>&1)" in
    *mikefarah/yq*" version v4."* | *mikefarah/yq*" version 4."*) ;;
    *) die "This yq cannot read vms/*.yml. mikefarah yq v4 is required. Run: brew install yq (and remove any other yq first)" ;;
  esac
}

# Usage: load_vm_config <name> <sandbox|vm>
# Sets VM_DISTRO, VM_MEMORY, VM_CPUS, VM_DISK, VM_ISOLATED and VM_USER_DATA.
# Anything unset is empty. VM_USER_DATA is a temp file, removed on exit.
load_vm_config() {
  require_yq
  [ -f "$ROOT/vms/_defaults.yml" ] || die "Missing vms/_defaults.yml."

  VM_TMP=$(mktemp -d) || die "Could not create a temp directory."
  trap 'rm -rf "$VM_TMP"' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  # Check each file by itself, so that errors name the right one.
  vm_name=$1
  vm_kind=$2
  set --
  for vm_file in _defaults "$vm_name"; do
    yq eval -o=json '.' "$ROOT/vms/$vm_file.yml" > "$VM_TMP/check.json" ||
      die "Could not read vms/$vm_file.yml."
    vm_state=$(python3 "$ROOT/scripts/vm-config.py" check "$vm_kind" "vms/$vm_file.yml" "$VM_TMP/check.json") || exit 1
    # A file with only comments has nothing to merge.
    [ "$vm_state" = empty ] || set -- "$@" "$ROOT/vms/$vm_file.yml"
  done
  [ $# -gt 0 ] || die "vms/_defaults.yml and vms/$vm_name.yml have no settings."

  # The VM file overrides single values. Lists are appended.
  yq eval-all '. as $i ireduce ({}; . *+ $i)' "$@" > "$VM_TMP/merged.yml" ||
    die "Could not merge vms/$vm_name.yml with vms/_defaults.yml."
  yq eval -o=json '.' "$VM_TMP/merged.yml" > "$VM_TMP/merged.json" ||
    die "Could not read the merged settings for $vm_name."
  vm_settings=$(python3 "$ROOT/scripts/vm-config.py" settings "$vm_kind" "vms/$vm_name.yml" "$VM_TMP/merged.json") || exit 1

  VM_DISTRO=$(printf '%s\n' "$vm_settings" | sed -n 1p)
  VM_MEMORY=$(printf '%s\n' "$vm_settings" | sed -n 2p)
  VM_CPUS=$(printf '%s\n' "$vm_settings" | sed -n 3p)
  VM_DISK=$(printf '%s\n' "$vm_settings" | sed -n 4p)
  VM_ISOLATED=$(printf '%s\n' "$vm_settings" | sed -n 5p)
  VM_USER_DATA=""
  if [ "$(printf '%s\n' "$vm_settings" | sed -n 6p)" = 1 ]; then
    VM_USER_DATA="$VM_TMP/user-data.yml"
    {
      echo '#cloud-config'
      yq eval '.cloud_init' "$VM_TMP/merged.yml"
    } > "$VM_USER_DATA" || die "Could not write the cloud-init data for $vm_name."
  fi
}

# Usage: wait_cloud_init <name> <delete command>
wait_cloud_init() {
  echo "Waiting for cloud-init in $1. This can take a few minutes."
  ci_code=0
  ci_status=$(orb -m "$1" -u root sh -c '
    command -v cloud-init >/dev/null 2>&1 || { echo "cloud-init is not installed."; exit 1; }
    timeout 1200 cloud-init status --wait --long
  ' </dev/null 2>&1) || ci_code=$?
  case "$ci_status" in
    *"status: disabled"*) ci_code=1 ;;
  esac
  [ "$ci_code" -ne 0 ] || return 0

  printf '%s\n' "$ci_status" >&2
  ci_log="orb -m $1 -u root cat /var/log/cloud-init-output.log /var/log/cloud-init.log"
  case "$ci_code" in
    # cloud-init finished, but skipped or worked around something.
    2) echo "Warning: cloud-init finished in $1 with the problems above. Read its log: $ci_log" >&2 ;;
    124) die "cloud-init in $1 did not finish within 20 minutes, so setup stopped. Read its log: $ci_log
Then fix the YAML file, delete the VM with '$2', and create it again." ;;
    *) die "cloud-init failed in $1, so setup stopped. Read its log: $ci_log
Then fix the YAML file, delete the VM with '$2', and create it again." ;;
  esac
}
