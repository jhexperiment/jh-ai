"""Run hermes-plugin against the real Hermes Slack adapter, inside the Hermes container:

    /opt/hermes/.venv/bin/python test/test_hermes_plugin.py
"""

import asyncio
import importlib.util
import os
import sys
import tempfile
import types
from pathlib import Path

os.environ["HERMES_HOME"] = tempfile.mkdtemp()
sys.path.insert(0, "/opt/hermes")

from gateway.config import PlatformConfig
from plugins.platforms.slack.adapter import SlackAdapter

PLUGIN = Path(__file__).resolve().parent.parent / "hermes-plugin" / "__init__.py"
spec = importlib.util.spec_from_file_location("slack_ide_posts", PLUGIN)
plugin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(plugin)

ME, OTHER, BOT = "U0ME", "U0OTHER", "U0HERMES"


class FakeSlack:
    async def users_info(self, user, **kw):
        return {"ok": True, "user": {"id": user, "name": user, "is_bot": user == BOT}}

    def __getattr__(self, name):
        async def noop(**kw):
            return {"ok": True}
        return noop


async def delivered(event, *, install=True, users=(ME,)):
    """Whether the adapter hands this message to the agent, and as a human."""
    adapter = SlackAdapter(PlatformConfig(enabled=True, token="xoxb-test", extra={"api_human_users": list(users)}))
    slack = FakeSlack()
    adapter._app = types.SimpleNamespace(client=slack)
    adapter._bot_user_id = BOT
    adapter._team_clients["T1"] = slack
    adapter._team_bot_user_ids["T1"] = BOT
    received = []

    async def handle_message(message):
        received.append(message)

    adapter.handle_message = handle_message
    if install:
        plugin.wire_slack(adapter._app, adapter)
        plugin.wire_slack(adapter._app, adapter)
    base = {"type": "message", "channel": "C1", "channel_type": "channel", "team": "T1",
            "ts": "1798700000.000100", "text": f"<@{BOT}> hello", "app_id": "A1",
            "bot_id": "B1", "bot_profile": {"name": "Hermes IDE Bridge"}}
    await adapter._handle_slack_message({**base, **event})
    return bool(received) and not received[0].source.is_bot


async def main():
    cases = [
        ("without the plugin, a listed user's app post is dropped", {"user": ME}, {"install": False}, False),
        ("listed user's app post", {"user": ME}, {}, True),
        ("unlisted user's app post", {"user": OTHER}, {}, False),
        ("real bot message", {"user": ME, "subtype": "bot_message"}, {}, False),
        ("bot profile", {"user": ME, "user_profile": {"is_bot": True}}, {}, False),
        ("post with no user", {"user": None}, {}, False),
        ("Hermes's own post, even if listed", {"user": BOT}, {"users": (ME, BOT)}, False),
    ]
    failed = 0
    for name, event, options, expected in cases:
        ok = await delivered(event, **options) == expected
        failed += not ok
        print("ok  " if ok else "FAIL", name, "->", "delivered" if expected else "dropped")
    sys.exit(bool(failed))


asyncio.run(main())
