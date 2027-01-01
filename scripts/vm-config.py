"""Check VM settings for scripts/vm-config.sh.

Reads JSON that yq made from vms/*.yml, because macOS python3 has no YAML parser.

  vm-config.py check <sandbox|vm> <label> <json>     prints "empty" or "ok"
  vm-config.py settings <sandbox|vm> <label> <json>  prints one setting per line
"""
import json
import re
import sys

SETTINGS = ("distro", "memory", "cpus", "disk", "isolated")
NAME = r"[a-z0-9][a-z0-9._-]*"


def load(path, label):
    def unique(pairs):
        keys = [key for key, _ in pairs]
        for key in keys:
            if keys.count(key) > 1:
                sys.exit(f"{label}: '{key}' is set twice in the same section.")
        return dict(pairs)

    with open(path, encoding="utf-8") as file:
        text = file.read().strip()
    if not text:
        return {}
    try:
        data = json.loads(text, object_pairs_hook=unique)
    except ValueError:
        sys.exit(f"{label}: expected one YAML document.")
    return {} if data is None else data


def check(data, label, sandbox):
    if not isinstance(data, dict):
        sys.exit(f"{label}: expected 'machine:' and 'cloud_init:' sections.")
    for key, section in data.items():
        if key not in ("machine", "cloud_init"):
            sys.exit(f"{label}: unknown section '{key}'. Use 'machine' and 'cloud_init'.")
        if not isinstance(section, dict):
            sys.exit(f"{label}: '{key}:' has no settings. Add some, or comment the line out.")

    machine = data.get("machine", {})
    if sandbox:
        if "isolated" in machine:
            sys.exit(f"{label}: 'isolated' is not allowed here. A Hermes sandbox is always isolated.")
        if "mounts" in machine or "mounts" in data.get("cloud_init", {}):
            sys.exit(f"{label}: 'mounts' is not allowed here. A sandbox gets its mounts from docker/hermes/docker-compose.yml.")
    for key, value in machine.items():
        if key not in SETTINGS:
            sys.exit(f"{label}: unknown machine setting '{key}'. Use {', '.join(SETTINGS)}.")
        text = value if isinstance(value, str) else ""
        if key == "distro":
            if not re.fullmatch(f"{NAME}(:{NAME})?", text):
                sys.exit(f"{label}: 'distro' must look like ubuntu or ubuntu:noble.")
            if sandbox and text.split(":")[0] not in ("ubuntu", "debian"):
                sys.exit(f"{label}: a Hermes sandbox needs ubuntu or debian, because its firewall is installed with apt.")
        elif key in ("memory", "disk"):
            if not re.fullmatch(r"[1-9][0-9]*[MGT]", text):
                sys.exit(f"{label}: '{key}' must be a whole number with M, G or T, such as 4G.")
        elif key == "cpus":
            if isinstance(value, bool) or not re.fullmatch(r"[1-9][0-9]*", str(value)):
                sys.exit(f"{label}: 'cpus' must be a whole number, such as 2.")
        elif not isinstance(value, bool):
            sys.exit(f"{label}: 'isolated' must be true or false.")


def main():
    action, kind, label, path = sys.argv[1:]
    data = load(path, label)
    check(data, label, kind == "sandbox")
    if action == "check":
        print("ok" if data else "empty")
        return
    machine = data.get("machine", {})
    if "distro" not in machine:
        sys.exit(f"{label}: 'distro' is not set. Set it in vms/_defaults.yml.")
    for key in SETTINGS[:4]:
        print(machine.get(key, ""))
    print(1 if machine.get("isolated") else 0)
    print(1 if data.get("cloud_init") else 0)


main()
