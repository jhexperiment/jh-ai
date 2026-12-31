"""Clean a Hermes profile for Git. Used by scripts/hermes-backup.sh.

  build <data-dir> <profile>  Runs in the Hermes container. Writes a tar of the
                              cleaned profile to stdout and leaves no files behind.
  check <dir>                 Runs on the Mac. Checks the unpacked result again.

It reads the profile directly because `hermes profile export` masks anything that
looks like a secret, which breaks code in skills and plugins (`api_key=***`).
Instead, this copies files unchanged and stops if it finds a secret. Messages
name the file and setting, never the value.

`check` has to work with the Python that ships with macOS: 3.9, standard library.
"""
import io
import json
import os
import re
import stat
import sys
import tarfile

KEEP_FILES = ("config.yaml", "SOUL.md")
KEEP_DIRS = ("skills", "scripts", "plugins")
JOB_FIELDS = (
    "id", "name", "prompt", "schedule", "schedule_display", "timezone", "skill", "skills",
    "script", "no_agent", "enabled", "enabled_toolsets", "model", "provider", "deliver",
    "failure_deliver", "workdir", "context_from", "monitor_script", "monitor_url", "wrap_response",
)
REMOVED_KEYS = ("password_hash", "secret")  # under dashboard.basic_auth

# State, caches, and anything Git should not hold, at any depth.
SKIP_NAMES = re.compile(
    r"\.locks|.*\.lock|\.usage\.json|\.curator_.*|\.DS_Store|\.git|__pycache__|node_modules"
    r"|\.?venv|site-packages|\.cache|\.(pytest|mypy|ruff)_cache|\.(tox|nox)"
    r"|.*\.(pyc|pyo|log|pid|sock|tmp)|.*\.(db|sqlite3?)(-wal|-shm|-journal)?", re.I)
# Skipped too, but reported, because someone may expect to find them.
CREDENTIAL_NAMES = re.compile(
    r"\.env(?!\.(example|sample|template)$)(\..*)?|\.op\.env|auth\.json|credentials\.json|token\.json"
    r"|.*\.(pem|key|p12|pfx)|id_(rsa|dsa|ecdsa|ed25519).*|\.netrc|\.npmrc|\.pypirc|\.git-credentials"
    r"|\.ssh|\.aws|\.gnupg", re.I)

# Formats that are almost never anything but a real credential.
TOKENS = (
    ("private key", r"-----BEGIN [A-Z ]*PRIVATE KEY-----\s+[A-Za-z0-9+/=]{40}"),
    ("age key", r"AGE-SECRET-KEY-1[0-9A-Z]{50}"),
    ("Slack token", r"\bxox[a-z]-[0-9]{8,}-[0-9A-Za-z-]{16,}|\bxapp-[0-9]-[A-Z0-9]{8,}-[0-9]{8,}-[0-9a-f]{32,}"),
    ("Slack webhook", r"hooks\.slack\.com/services/T[A-Z0-9]{8,}/B[A-Z0-9]{8,}/[A-Za-z0-9]{20,}"),
    ("GitHub token", r"\bgh[pousr]_[A-Za-z0-9]{36}|\bgithub_pat_[A-Za-z0-9_]{60}"),
    ("API key", r"\bsk-(?=[A-Za-z_-]*[0-9])[A-Za-z0-9_-]{40,}|\bxai-[A-Za-z0-9]{60}|\b(?:crsr|grok)_[A-Za-z0-9]{40}"),
    ("AWS key", r"\bAKIA(?!IOSFODNN7EXAMPLE)[0-9A-Z]{16}\b"),
    ("Google API key", r"\bAIza[0-9A-Za-z_-]{35}"),
    ("Hugging Face token", r"\bhf_[A-Za-z]{34}\b"),
    ("GitLab token", r"\bglpat-[0-9A-Za-z_-]{20}"),
    ("npm token", r"\bnpm_[A-Za-z0-9]{36}\b"),
    ("Telegram bot token", r"\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}\b"),
    ("JWT", r"\beyJ[A-Za-z0-9_-]{16,}\.eyJ[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{20,}"),
)
TOKENS = tuple((label, re.compile(pattern)) for label, pattern in TOKENS)

SECRET_KEY = re.compile(
    r"(?:^|_)(?:api_?keys?|tokens?|secrets?|passwords?|passwd|passphrase|credentials?|private_key|access_key"
    r"|signing_key|encryption_key|authorization|bearer|cookies?|webhook_url|password_hash|pat)$")
WEAK_KEY = re.compile(r"(?:^|_)key$")  # also hotkeys and IDs, so only long values count
SECRET_FLAG = re.compile(r"--?[\w-]*(?:key|token|secret|password)", re.I)
PLACEHOLDERS = {"none", "null", "empty", "dummy", "changeme", "not-needed", "no-key-required", "lm-studio", "***"}
URL_LOGIN = re.compile(r"[a-z][a-z0-9+.-]*://[^/\s@:]*:([^/\s@]+)@", re.I)
URL_QUERY = re.compile(r"[?&](?:api_?key|(?:access_)?token|key|secret|sig|signature|password)=([^&\s\"']{8,})", re.I)


def die(message):
    sys.exit("Export stopped: " + message)


def note(message):
    print(message, file=sys.stderr)


def snake(key):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", str(key)).replace("-", "_").lower()


def is_path(value):
    return bool(re.fullmatch(r"(?:~|\.{1,2})?(?:/[\w.@-]{1,31})+/?", value))


def is_reference(value):
    """True when the value only points at a secret, or is a placeholder."""
    rest = re.sub(r"\$\{[^}]+\}|\$[A-Z_][A-Z0-9_]*", "", value)
    rest = re.sub(r"^(?:bearer|basic|token)\b", "", rest.strip(), flags=re.I).strip()
    return (not rest or rest.lower() in PLACEHOLDERS or is_path(rest)
            or bool(re.match(r"(?:env|file|op|bw|vault|keychain):", rest)))


def looks_random(value):
    if re.fullmatch(r"[0-9a-f]{48,}", value):
        return True
    return (bool(re.fullmatch(r"[A-Za-z0-9_+/=-]{32,}", value)) and not is_path(value)
            and all(re.search(c, value) for c in ("[a-z]", "[A-Z]", "[0-9]")))


def secret_value(key, value):
    """Why this setting looks like a literal secret, or None."""
    if isinstance(value, bool) or value is None:
        return None
    name = snake(key)
    if not isinstance(value, str):
        return "a password" if re.search(r"(?:^|_)pass(?:word|wd|phrase)$", name) else None
    if not value.strip():
        return None
    if not is_reference(value):
        if SECRET_KEY.search(name) and (len(value) >= 8 or re.search(r"pass|secret", name)):
            return "a literal secret"
        if WEAK_KEY.search(name) and len(value) >= 16 and " " not in value:
            return "a literal key"
    for pattern in (URL_LOGIN, URL_QUERY):
        for match in pattern.finditer(value):
            if not is_reference(match.group(1)):
                return "a login or token in a URL"
    if any(looks_random(piece) for piece in re.split(r"[\s,;:\"']+", value)):
        return "a long random value"
    return None


def literal_secrets(node, path="", key=""):
    """Yield (setting, reason) for each literal secret in parsed YAML or JSON."""
    if isinstance(node, dict):
        if set(node) == {"encoding", "value"} and node["value"]:
            yield path, "a stored secret"
            return
        for name, value in node.items():
            for hit in literal_secrets(value, "%s.%s" % (path, name) if path else str(name), str(name)):
                yield hit
    elif isinstance(node, list):
        for i, value in enumerate(node):
            here = "%s[%d]" % (path, i)
            if isinstance(value, str):
                flag, _, inline = value.partition("=")
                previous = node[i - 1] if i else None
                if (SECRET_FLAG.fullmatch(flag) and inline and not is_reference(inline)) or (
                        isinstance(previous, str) and SECRET_FLAG.fullmatch(previous)
                        and not value.startswith("-") and not is_reference(value)):
                    yield here, "a secret passed as an argument"
                    continue
            for hit in literal_secrets(value, here, key):
                yield hit
    else:
        reason = secret_value(key, node)
        if reason:
            yield path, reason


def token_hits(data):
    text = data.decode("utf-8", "replace")
    for label, pattern in TOKENS:
        for match in pattern.finditer(text):
            yield text.count("\n", 0, match.start()) + 1, label


def skipped(name):
    return bool(SKIP_NAMES.fullmatch(name) or CREDENTIAL_NAMES.fullmatch(name))


# --- build: in the container ---

def read_file(path):
    """(bytes, executable) of a regular file, or None. Never follows a symlink."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        if os.path.islink(path) or not os.path.exists(path):
            return None
        raise
    with os.fdopen(fd, "rb") as f:
        info = os.fstat(f.fileno())
        return (f.read(), bool(info.st_mode & stat.S_IXUSR)) if stat.S_ISREG(info.st_mode) else None


def strip_login(text):
    """Remove the dashboard login from config.yaml, leaving every other line as it is."""
    import yaml

    def pairs(node, key):
        if isinstance(node, yaml.MappingNode):
            return [(k, v) for k, v in node.value if getattr(k, "value", None) == key]
        return []

    before = yaml.safe_load(text)
    if not isinstance(before, dict):
        die("config.yaml is not a set of settings.")
    cuts, inserts = [], []
    for _, dashboard in pairs(yaml.compose(text, Loader=yaml.SafeLoader), "dashboard"):
        for auth_key, auth in pairs(dashboard, "basic_auth"):
            found = [pair for name in REMOVED_KEYS for pair in pairs(auth, name)]
            for key, value in found:
                start = text.rfind("\n", 0, key.start_mark.index) + 1
                end = value.end_mark.index
                if text[end - 1] != "\n":
                    newline = text.find("\n", end)
                    line_end = len(text) if newline < 0 else newline + 1
                    if not re.fullmatch(r"\s*(#.*)?\s*", text[end:line_end]):
                        die("dashboard.basic_auth in config.yaml is written on one line. Put each setting on its own line.")
                    end = line_end
                if text[start:key.start_mark.index].strip():
                    die("dashboard.basic_auth in config.yaml is written on one line. Put each setting on its own line.")
                cuts.append((start, end))
            if found and len(found) == len(auth.value):
                inserts.append(text.index(":", auth_key.end_mark.index) + 1)
    edits = [(start, end, "") for start, end in cuts] + [(at, at, " {}") for at in inserts]
    for start, end, new in sorted(edits, reverse=True):
        text = text[:start] + new + text[end:]

    auth = (before.get("dashboard") or {}).get("basic_auth") or {}
    removed = [auth.pop(name) for name in REMOVED_KEYS if name in auth]
    try:
        same = yaml.safe_load(text) == before
    except yaml.YAMLError:
        same = False
    if not same:
        die("could not remove the dashboard login from config.yaml without changing other settings.")
    return text, removed


def clean_jobs(data):
    try:
        jobs = json.loads(data)["jobs"]
        jobs = [{field: job[field] for field in JOB_FIELDS if field in job} for job in jobs]
    except (ValueError, KeyError, TypeError):
        die("cron/jobs.json is not in the expected format.")
    jobs.sort(key=lambda job: str(job.get("id")))
    return {"jobs": jobs}


def known_secrets(homes):
    """Secrets this agent uses, so a copy of one is found whatever it looks like."""
    found = {}

    def add(value, source):
        if isinstance(value, str) and len(value) >= 8 and not is_reference(value):
            found.setdefault(value.encode(), source)

    def walk(node, source, key=""):
        if isinstance(node, dict):
            for name, value in node.items():
                walk(value, source, name)
        elif isinstance(node, list):
            for value in node:
                walk(value, source, key)
        elif SECRET_KEY.search(snake(key)) or WEAK_KEY.search(snake(key)):
            add(node, "%s in %s" % (key, source))

    walk(dict(os.environ), "the container environment")
    for home in homes:
        env = read_file(os.path.join(home, ".env"))
        values = {}
        for line in (env[0].decode("utf-8", "replace") if env else "").splitlines():
            match = re.match(r"\s*(?:export\s+)?(\w+)\s*=\s*(.*?)\s*$", line)
            if match:
                quoted = re.match(r"(['\"])(.*?)\1", match.group(2))
                values[match.group(1)] = quoted.group(2) if quoted else re.split(r"\s+#", match.group(2))[0]
        walk(values, ".env")
        auth = read_file(os.path.join(home, "auth.json"))
        if auth:
            try:
                walk(json.loads(auth[0]), "auth.json")
            except ValueError:
                die("auth.json could not be read, so the export cannot be checked against it.")
    return found


def build(root, profile):
    home = root if profile == "default" else os.path.join(root, "profiles", profile)
    if not os.path.isfile(os.path.join(home, "config.yaml")):
        die("this agent has no profile named '%s' with a config.yaml." % profile)

    files, left_out, problems = {}, [], []
    for name in KEEP_FILES:
        entry = read_file(os.path.join(home, name))
        if entry:
            files[name] = (entry[0], False)
        elif name == "config.yaml":
            die("config.yaml is not a regular file.")

    def failed(error):
        raise error

    for top in KEEP_DIRS:
        base = os.path.join(home, top)
        if os.path.islink(base):
            left_out.append(top + " (link)")
            continue
        if not os.path.isdir(base):
            continue
        for folder, dirs, names in os.walk(base, onerror=failed):
            rel = os.path.relpath(folder, home)
            for name in sorted(dirs + names):
                path = os.path.join(rel, name)
                if CREDENTIAL_NAMES.fullmatch(name):
                    left_out.append(path + " (credential file)")
                elif os.path.islink(os.path.join(home, path)) and not skipped(name):
                    left_out.append(path + " (link)")
                elif name in names and not skipped(name):
                    entry = read_file(os.path.join(home, path))
                    if entry:
                        files[path] = entry
            # ".install-*" folders are half-finished plugin installs, and the skill hub
            # keeps downloads that nobody approved yet in "quarantine".
            unwanted = ("index-cache", "quarantine") if os.path.basename(folder) == ".hub" else ()
            dirs[:] = [d for d in dirs if not skipped(d) and not d.startswith(".install-") and d not in unwanted]

    try:
        config, removed = strip_login(files["config.yaml"][0].decode("utf-8-sig"))
    except UnicodeDecodeError:
        die("config.yaml is not UTF-8.")
    files["config.yaml"] = (config.encode(), False)
    import yaml
    problems += ["config.yaml: %s is %s" % hit for hit in literal_secrets(yaml.safe_load(config))]

    jobs = read_file(os.path.join(home, "cron", "jobs.json"))
    if jobs:
        cleaned = clean_jobs(jobs[0])
        problems += ["cron/jobs.json: %s is %s" % hit for hit in literal_secrets(cleaned)]
        files["cron/jobs.json"] = ((json.dumps(cleaned, indent=2, ensure_ascii=False) + "\n").encode(), False)

    known = known_secrets({root, home})
    for value in removed:
        if isinstance(value, str) and len(value) >= 8:
            known.setdefault(value.encode(), "dashboard.basic_auth")
    for path, (data, _) in sorted(files.items()):
        problems += ["%s: contains %s" % (path, source) for value, source in known.items() if value in data]
        problems += ["%s:%d: looks like a %s" % (path, line, label) for line, label in token_hits(data)]
    if problems:
        die("secrets found. Move them to .env, then export again.\n  " + "\n  ".join(dict.fromkeys(problems)))

    for path in left_out:
        note("Left out: " + path)
    with tarfile.open(fileobj=sys.stdout.buffer, mode="w|") as tar:
        for path, (data, executable) in sorted(files.items()):
            info = tarfile.TarInfo(path)
            info.size = len(data)
            info.mode = 0o755 if executable else 0o644
            tar.addfile(info, io.BytesIO(data))


# --- check: on the Mac ---

def check(root):
    problems, count = [], 0
    if not os.path.isfile(os.path.join(root, "config.yaml")):
        die("the export has no config.yaml.")
    for folder, dirs, names in os.walk(root):
        rel = os.path.relpath(folder, root)
        for name in dirs + names:
            path = os.path.normpath(os.path.join(rel, name))
            full = os.path.join(root, path)
            allowed = path in KEEP_FILES + KEEP_DIRS + ("cron", os.path.join("cron", "jobs.json"))
            if os.path.islink(full) or skipped(name) or not (allowed or path.split(os.sep)[0] in KEEP_DIRS):
                problems.append(path + ": should not be in the export")
            elif name in names:
                count += 1
                with open(full, "rb") as f:
                    problems += ["%s:%d: looks like a %s" % (path, line, label) for line, label in token_hits(f.read())]
    with open(os.path.join(root, "config.yaml"), encoding="utf-8") as f:
        section = []  # (indent, key) of the enclosing settings
        for line in f:
            match = re.match(r"( *)[\"']?(\w+)[\"']?\s*:", line)
            if match:
                indent = len(match.group(1))
                section = [s for s in section if s[0] < indent] + [(indent, match.group(2))]
                keys = [key for _, key in section]
                if keys[:2] == ["dashboard", "basic_auth"] and keys[-1] in REMOVED_KEYS:
                    problems.append("config.yaml: still has the dashboard login")
    jobs = os.path.join(root, "cron", "jobs.json")
    if os.path.isfile(jobs):
        with open(jobs, encoding="utf-8") as f:
            data = json.load(f)
        if set(data) != {"jobs"} or any(set(job) - set(JOB_FIELDS) for job in data["jobs"]):
            problems.append("cron/jobs.json: has more than job definitions")
    if problems:
        die("the result did not pass the final check.\n  " + "\n  ".join(problems))
    note("Checked %d files." % count)


if len(sys.argv) == 4 and sys.argv[1] == "build":
    build(sys.argv[2], sys.argv[3])
elif len(sys.argv) == 3 and sys.argv[1] == "check":
    check(sys.argv[2])
else:
    sys.exit("Usage: hermes-profile-export.py build <data-dir> <profile> | check <dir>")
