# Shared by hermes-backup.sh and hermes-audit.sh, which set ROOT and define die().
# Keeps their files out of this repo and the folders that an agent can see.
# See "Refused folders" in docs/Hermes Agent/Backup.md.

# Agents can change files in the folders they see. Comparing the folders themselves
# also catches symlinks and a different case, which macOS treats as the same path.
# Names are compared too, because a shared folder may not exist yet.
# Usage: require_private <folder>   Needs AGENT_FOLDERS, one folder per line.
require_private() {
  printf '%s\n%s\n' "$ROOT" "$AGENT_FOLDERS" | python3 -c '
import os, sys

def inside(path, folder):
    path, folder = path.rstrip("/"), folder.rstrip("/")
    if (path.casefold() + "/").startswith(folder.casefold() + "/"):
        return True
    while path:
        try:
            if os.path.samefile(path, folder or "/"):
                return True
        except OSError:
            pass
        path = path.rpartition("/")[0]
    return False

path = os.path.realpath(sys.argv[1])
for folder in sys.stdin.read().split("\n"):
    if folder and any(inside(path, f) for f in (os.path.abspath(folder), os.path.realpath(folder))):
        sys.exit("%s is inside %s, which is this repo or a folder an agent can see. Choose another folder." % (sys.argv[1], folder))
' "$1" || exit 1
}
