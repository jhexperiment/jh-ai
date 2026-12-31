#!/opt/hermes/.venv/bin/python3
"""Git credential helper: mints a short-lived GitHub App installation token.

Reads app.json next to this script:
  {"app_id": "123", "installation_id": "456", "key_path": "/path/key.pem"}

git calls it with "get". Run it with "check" to list the repos it can reach,
or "identity" to print the bot's commit name and email.
"""
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import jwt

CFG = json.loads((Path(__file__).resolve().parent / "app.json").read_text())
API = CFG.get("api", "https://api.github.com")


def call(method, path, bearer):
    req = urllib.request.Request(API + path, method=method, headers={
        "Authorization": f"Bearer {bearer}",
        "Accept": "application/vnd.github+json",
        "User-Agent": "hermes-github-app",
    })
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return json.load(resp)
    except urllib.error.URLError as err:
        sys.exit(f"{method} {path} failed: {err}")


def app_jwt():
    now = int(time.time())
    claims = {"iat": now - 60, "exp": now + 540, "iss": str(CFG["app_id"])}
    return jwt.encode(claims, Path(CFG["key_path"]).read_text(), algorithm="RS256")


def mint():
    return call("POST", f"/app/installations/{CFG['installation_id']}/access_tokens", app_jwt())


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else ""
    if action == "check":
        grant = mint()
        repos = call("GET", "/installation/repositories?per_page=100", grant["token"])
        print("expires:", grant["expires_at"])
        print("permissions:", grant["permissions"])
        print("repos:", [r["full_name"] for r in repos["repositories"]])
    elif action == "identity":
        slug = call("GET", "/app", app_jwt())["slug"]
        bot = call("GET", f"/users/{slug}%5Bbot%5D", mint()["token"])
        print(f"{slug}[bot]")
        print(f"{bot['id']}+{slug}[bot]@users.noreply.github.com")
    elif action == "get":
        ask = dict(l.split("=", 1) for l in sys.stdin.read().splitlines() if "=" in l)
        if ask.get("protocol") == "https" and ask.get("host") == "github.com":
            print("username=x-access-token")
            print("password=" + mint()["token"])


main()
