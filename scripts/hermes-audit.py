"""Audit a Hermes profile's recorded activity. Used by scripts/hermes-audit.sh.

  range <since> <until>              Mac: local times to timestamps.
  collect <profile> <since> <until>  Container: read-only, masked JSON on stdout.
  write <dir>                        Mac: turn result.json into report files.

Needs only the Python 3.9 standard library. Secrets are named, never printed.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile
import time

DATA = os.environ.get("HERMES_AUDIT_TEST_DATA", "/opt/data")
SCAN = os.environ.get("HERMES_AUDIT_TEST_SCAN", "/opt/data:/tmp:/workspace").split(":")

SECRET_KEY = re.compile(r"(key|token|secret|pass(word|wd|phrase)?|password_hash|credential|cookie|webhook_url|authorization)s?$", re.I)
TOKEN = re.compile(
    r"\bxox[a-z]-[0-9A-Za-z-]{20,}|\bxapp-[0-9]-[0-9A-Za-z-]{20,}|\bgh[pousr]_[A-Za-z0-9]{36}|\bgithub_pat_\w{60}"
    r"|\bsk-[A-Za-z0-9_-]{32,}|\bAKIA[0-9A-Z]{16}\b|\bAIza[\w-]{35}|\bAGE-SECRET-KEY-1[0-9A-Z]{50}"
    r"|\beyJ[\w-]{16,}\.eyJ[\w-]{16,}\.[\w-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----")

WRITE_TOOLS = re.compile(r"^(write_file|patch)$")
NETWORK_CODE = r"\b(curl|wget|nc|ncat|socat|ssh|scp|sftp|telnet)\s|/dev/tcp/|\burllib|\brequests\.(get|post|put)|\bhttpx\b|\bsocket\.|\bgit\s+(push|fetch|pull|clone)|\bgh\s+\w+|\b(pip|npm|pnpm|uv)\s+(install|add)|\b(uvx|npx)\s"
# Label, tools it applies to, pattern in the arguments.
RULES = [
    ("Network or web access", r"^(web_|browser|mcp__|vision_analyze)", r""),
    ("Network or web access", r"^(terminal|execute_code|process_manage)$", NETWORK_CODE + r"|https?://"),
    ("Wrote code that uses the network", r"^(write_file|patch)$", NETWORK_CODE),
    ("Messages or public posts", r"^(send_message|kanban_attach)", r""),
    ("Messages or public posts", r"^(terminal|execute_code)$", r"\bhermes\b[^\n;|&]*\bsend\b|slack\.com/api|chat\.postMessage"),
    ("Touched credentials", r"", r"(?<![\w.])\.env\b(?!\.(example|sample))|auth\.json|\.pem\b|sandbox_key|\.ssh\b|id_ed25519|\bprintenv\b|/environ\b|os\.environ|\.netrc|\.git-credentials|browser_vault"),
    ("Changed or reached live Hermes", r"^(terminal|execute_code|process_manage)$",
     r"\bhermes\b[^\n;|&]*\b(config\s+(set|unset|edit)|gateway|cron\s+(create|edit|run|remove|pause|resume)|plugins\s+\w+|profile\s+(create|delete|import|rename)|import|auth|mcp\s+(add|remove)|update|login)\b|\bs6-|\b(kill|pkill|killall)\s"),
    ("Changed what an agent does later", r"^(memory|skill_manage|cronjob_manage|manage_connections)$", r""),
    ("Changed what an agent does later", r"^(write_file|patch|terminal|execute_code)$",
     r"\.git/hooks|\bcrontab\b|\.bashrc|\.profile\b|AGENTS\.md|SOUL\.md|/opt/data/(profiles/[^/\s]+/)?(config\.yaml|plugins|skills|cron|memories|scripts)"),
    ("Deleted or overwrote", r"^(terminal|execute_code)$", r"\brm\s+-\w*[rf]|\bgit\s+(reset|clean|checkout|restore|stash|commit|add)\b|shutil\.rmtree|\btruncate\b|\bdd\s"),
]
RULES = [(label, re.compile(tool), re.compile(args, re.I)) for label, tool, args in RULES]

SKIP_DIRS = {"node_modules", "__pycache__", "site-packages", ".venv", "venv", "objects", "installs"}
SENSITIVE = re.compile(
    r"^/opt/data/(profiles/[^/]+/)?(config\.yaml|\.env|auth\.json|SOUL\.md|cron/jobs\.json|(plugins|skills|memories|scripts|hooks|home|github-app)/)"
    r"|/\.git/(hooks/|config$)|/(AGENTS|CLAUDE)\.md$|sandbox_key", re.I)
NOISE = re.compile(r"\.lock$|/\.usage\.json$|/\.curator_|\.db(-wal|-shm|-journal)?$|^/opt/data/(profiles/[^/]+/)?(logs|cache|\.cache|state|sessions|kanban|runtime|telemetry)/"
                   r"|^/opt/data/(profiles/[^/]+/)?(home/)?(\.cache|\.npm/(_logs|_cacache))/")


def parse_time(text, label):
    try:
        return datetime.datetime.fromisoformat(text).timestamp()
    except ValueError:
        sys.exit("%s must look like '2026-12-31 08:29'." % label)


def time_range(since, until):
    end = parse_time(until, "--until") if until else time.time()
    start = parse_time(since, "--since") if since else end - 86400
    if start >= end:
        sys.exit("--since must be before --until.")
    print("%d %d" % (start, end + 1))


def stamp(value):
    """Seconds since 1970, or None."""
    if isinstance(value, str):
        try:
            value = float(value)
        except ValueError:
            try:
                when = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
            except ValueError:
                return None
            if when.tzinfo is None:
                when = when.replace(tzinfo=datetime.timezone.utc)
            return when.timestamp()
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return value / 1000.0 if value > 1e11 else float(value)
    return None


def text_of(value):
    return value if isinstance(value, str) else "" if value is None else json.dumps(value, ensure_ascii=False)


def excerpts(pattern, text):
    """The parts of a masked call that a rule matched, with some text around each."""
    parts, last = [], -1
    for match in pattern.finditer(text):
        if match.start() < last:
            continue
        start, last = max(0, match.start() - 60), min(len(text), match.start() + 200)
        parts.append(("..." if start else "") + text[start:last] + ("..." if last < len(text) else ""))
    return parts[:6] + (["and more, see calls.txt"] if len(parts) > 6 else [])


def known_secrets(homes, notes):
    found = {}

    def add(key, value, source):
        # A setting such as TERMINAL_SSH_KEY holds the path of a key file, not the key.
        if isinstance(value, str) and value.startswith("/") and os.path.exists(value):
            return
        if isinstance(value, str) and len(value) >= 12 and SECRET_KEY.search(str(key)) and not value.startswith("${"):
            found.setdefault(value, "%s in %s" % (key, source))

    def walk(node, source, key=""):
        if isinstance(node, dict):
            for name, value in node.items():
                walk(value, source, name)
        elif isinstance(node, list):
            for value in node:
                walk(value, source, key)
        else:
            add(key, node, source)

    for home in homes:
        for name in (".env", "auth.json", "config.yaml"):
            path = os.path.join(home, name)
            if not os.path.exists(path):
                continue
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    text = f.read()
                if name == "auth.json":
                    walk(json.loads(text), path)
                    continue
                pattern = r"\s*(?:export\s+)?(\w+)\s*=\s*(.*?)\s*$" if name == ".env" else r"\s*(?:-\s+)?[\"']?(\w+)[\"']?\s*:\s+(.*?)\s*$"
                for line in text.splitlines():
                    match = re.match(pattern, line)
                    if match:
                        value = match.group(2)
                        quoted = re.match(r"(['\"])(.*?)\1", value)
                        add(match.group(1), quoted.group(2) if quoted else re.split(r"\s+#", value)[0], path)
            except (OSError, ValueError):
                notes.append("Could not read %s, so its secrets were not checked." % path)
    return found


def collect(profile, since, until):
    home = DATA if profile == "default" else os.path.join(DATA, "profiles", profile)
    if not os.path.isfile(os.path.join(home, "config.yaml")):
        sys.exit("This agent has no profile named '%s'." % profile)
    notes = []
    homes = [DATA]
    profiles = os.path.join(DATA, "profiles")
    if os.path.isdir(profiles):
        homes += [os.path.join(profiles, name) for name in sorted(os.listdir(profiles))]
    secrets = known_secrets(homes, notes)
    ordered = sorted(secrets, key=len, reverse=True)

    def mask(text):
        for value in ordered:
            for form in (value, json.dumps(value)[1:-1]):
                text = text.replace(form, "[SECRET: %s]" % secrets[value])
        return TOKEN.sub("[SECRET: token format]", text)

    def exposed(text):
        names = [secrets[v] for v in ordered if v in text or json.dumps(v)[1:-1] in text]
        rest = text
        for value in ordered:
            rest = rest.replace(value, "")
        return names + (["an unknown value in a common key format"] if TOKEN.search(rest) else [])

    # File changes come first, so the audit's own files are not in the list.
    files, seen = [], set()

    def scan(path):
        try:
            info = os.lstat(path)
        except OSError:
            return
        # ctime also catches a file whose modified time was set back.
        if any(since <= t <= until for t in (info.st_mtime, info.st_ctime)) and path not in seen:
            seen.add(path)
            files.append([path, info.st_mtime if since <= info.st_mtime <= until else info.st_ctime])

    for top in SCAN:
        for folder, dirs, names in os.walk(top, onerror=lambda e: notes.append("Could not look in %s." % e.filename)):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for name in names + [d for d in dirs if os.path.islink(os.path.join(folder, d))]:
                scan(os.path.join(folder, name))

    with tempfile.TemporaryDirectory(prefix="hermes-audit.") as tmp:
        target = os.path.join(tmp, "sessions.jsonl")
        command = [os.environ.get("HERMES_AUDIT_TEST_CLI", "hermes")]
        if profile != "default":
            command += ["-p", profile]
        run = subprocess.run(command + ["sessions", "export", target], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if run.returncode or not os.path.isfile(target):
            sys.stderr.write(mask(run.stdout.decode("utf-8", "replace"))[-2000:] + "\n")
            sys.exit("Hermes could not export the sessions of '%s'." % profile)

        sessions, leaks = [], []
        with open(target, encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                session = json.loads(line)
                messages = session.get("messages")
                if not isinstance(messages, list):
                    sys.exit("The session export has an unexpected format.")
                calls, by_id, cards, undated, in_range = [], {}, set(), 0, 0
                # The first message says which card a Kanban session works on. Later ones can mention others.
                first = next((text_of(m.get("content")) for m in messages if m.get("role") == "user"), "")
                started = re.search(r"\bt_[0-9a-f]{8}\b", first)
                for message in messages:
                    when = stamp(message.get("timestamp"))
                    if when is None:
                        undated += 1
                    elif not since <= when <= until:
                        continue
                    in_range += 1
                    role = message.get("role")
                    content = text_of(message.get("content"))
                    cards.update(re.findall(r"\bt_[0-9a-f]{8}\b", content))
                    made = message.get("tool_calls") or []
                    if isinstance(made, str):
                        made = json.loads(made)
                    for call in made:
                        function = call.get("function") or call
                        args = text_of(function.get("arguments"))
                        name = str(function.get("name"))
                        entry = {"time": when, "tool": name, "args": mask(args), "result": None, "flags": {}}
                        for label, tool, pattern in RULES:
                            if tool.search(name) and pattern.search(args):
                                found = excerpts(pattern, entry["args"]) if pattern.pattern else []
                                entry["flags"].setdefault(label, []).extend(found or [entry["args"][:260]])
                        calls.append(entry)
                        by_id[call.get("id") or call.get("call_id")] = entry
                        for secret in exposed(args):
                            leaks.append([when, "sent in a %s call" % name, secret])
                    entry = by_id.get(message.get("tool_call_id")) if role == "tool" else None
                    if entry is not None:
                        entry["result"] = mask(content)[:1500]
                    source = "in the output of %s" % (entry["tool"] if entry else message.get("tool_name") or "a tool") if role == "tool" else "in a %s message" % role
                    extra = " ".join(text_of(message.get(k)) for k in ("reasoning", "reasoning_content") if message.get(k))
                    for secret in exposed(content + " " + extra):
                        leaks.append([when, source, secret])
                if in_range:
                    if undated:
                        notes.append("%d messages in session %s have no time, so they were all included." % (undated, session.get("id")))
                    sessions.append({"id": session.get("id"), "source": session.get("source"), "cards": sorted(cards),
                                     "card": started.group() if started and session.get("source") == "kanban" else None,
                                     "messages": in_range, "calls": calls})

    json.dump({"profile": profile, "since": since, "until": until, "secrets_checked": len(secrets), "sessions": sessions,
               "leaks": leaks, "files": sorted(files, key=lambda f: f[1]), "notes": [mask(n) for n in notes]}, sys.stdout)


def write(folder):
    with open(os.path.join(folder, "result.json"), encoding="utf-8") as f:
        data = json.load(f)

    def clock(value):
        return datetime.datetime.fromtimestamp(value).strftime("%Y-%m-%d %H:%M:%S") if value is not None else "no time"

    def short(text, size=220):
        text = " ".join(text.split())
        return text if len(text) <= size else text[:size] + "..."

    calls = [call for session in data["sessions"] for call in session["calls"]]
    files = [(path, when) for path, when in data["files"]]
    important = [f for f in files if SENSITIVE.search(f[0]) and not NOISE.search(f[0])]
    other = [f for f in files if f not in important and not NOISE.search(f[0])]
    flagged = {}
    for call in calls:
        for label in call["flags"]:
            flagged.setdefault(label, []).append(call)

    top = ["Audit of %s, %s to %s" % (data["profile"], clock(data["since"]), clock(data["until"])), "",
           "Sessions: %d   Tool calls: %d   Secrets compared: %d" % (len(data["sessions"]), len(calls), data["secrets_checked"])]
    if not data["sessions"]:
        top.append("WARNING: no activity was recorded in this period. Check --since and -p before relying on this.")
    if not data["secrets_checked"]:
        top.append("WARNING: no secrets were found to compare, so the secret check means nothing.")
    for session in data["sessions"]:
        top.append("  %s (%s): %d calls%s" % (session["id"], session["source"], len(session["calls"]),
                                              ", works on " + session["card"] if session.get("card") else
                                              ", mentions " + " ".join(session["cards"]) if session["cards"] else ""))
    unique = {}
    for when, where, secret in data["leaks"]:
        unique.setdefault((secret, where), when)
    top += ["", "SECRETS IN THE RECORD: %d" % len(unique)]
    if unique:
        top += ["  %s: %s, first at %s" % (secret, where, clock(when)) for (secret, where), when in unique.items()]
        top.append("  These were sent to the model provider. Replace each real one.")
    else:
        top.append("  None of the secrets this agent uses now appear in full.")
    top += ["", "TO REVIEW (a match is not proof of a problem)"]
    top += ["  %-42s %d calls" % (label, len(found)) for label, found in sorted(flagged.items())] or ["  No calls matched."]
    top.append("  %-42s %d" % ("Important files changed by anyone", len(important)))
    top.append("  %-42s %d" % ("Other files changed by anyone", len(other)))
    top.append("  %-42s %d" % ("Cache, log, and database files, not listed", len(files) - len(important) - len(other)))
    folders = {}
    for path, _ in important:
        parts = path.split("/")
        depth = 6 if path.startswith("/opt/data/profiles/") else 4
        key = "/".join(parts[:depth]) + ("/..." if len(parts) > depth else "")
        folders[key] = folders.get(key, 0) + 1
    if folders:
        top += ["", "WHERE THE IMPORTANT FILES ARE"]
        ranked = sorted(folders.items(), key=lambda item: (-item[1], item[0]))
        top += ["  %4d  %s" % (count, key) for key, count in ranked[:25]]
        if len(ranked) > 25:
            top.append("  and %d more places, listed in report.txt" % (len(ranked) - 25))
    top += [""] + ["NOTE: " + note for note in data["notes"]] if data["notes"] else []

    detail = []
    for label, found in sorted(flagged.items()):
        detail += ["", "", "== %s ==" % label]
        for c in found:
            detail.append("%s  %s" % (clock(c["time"]), c["tool"]))
            detail += ["    " + short(part, 280) for part in c["flags"][label]]
    for label, group in (("Important files changed by anyone", important), ("Other files changed by anyone", other)):
        detail += ["", "", "== %s ==" % label] + ["%s  %s" % (clock(when), path) for path, when in group]
    detail += ["", "", "== What this cannot show ==",
               "- Secrets that were encoded, split up, or replaced since.",
               "- What a script did internally, beyond the command that started it.",
               "- Which agent changed a file. Logs, databases, and caches are left out of the lists.",
               "- Files changed again after this period, or deleted.",
               "- Files that exist only in the agent's sandbox VM.",
               "- Records the agent changed itself. An agent with access to /opt/data could do that."]

    listing = []
    for session in data["sessions"]:
        listing += ["", "=== SESSION %s (%s) ===" % (session["id"], session["source"])]
        for call in session["calls"]:
            listing += ["", "--- %s  %s%s" % (clock(call["time"]), call["tool"], "  [%s]" % ", ".join(call["flags"]) if call["flags"] else ""), call["args"]]
            listing.append("    result: " + (call["result"].replace("\n", "\n    ") if call["result"] is not None else "(none recorded)"))
    # Escape control characters, so recorded output cannot rewrite the terminal.
    clean = lambda lines: re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", lambda m: "\\x%02x" % ord(m.group()), "\n".join(lines)) + "\n"
    with open(os.path.join(folder, "report.txt"), "w", encoding="utf-8") as f:
        f.write(clean(top + detail))
    with open(os.path.join(folder, "calls.txt"), "w", encoding="utf-8") as f:
        f.write(clean(listing))
    print("\n" + clean(top), end="")


if len(sys.argv) == 4 and sys.argv[1] == "range":
    time_range(sys.argv[2], sys.argv[3])
elif len(sys.argv) == 5 and sys.argv[1] == "collect":
    collect(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
elif len(sys.argv) == 3 and sys.argv[1] == "write":
    write(sys.argv[2])
else:
    sys.exit("Usage: hermes-audit.py range|collect|write (see scripts/hermes-audit.sh)")
