"""Accept messages a person posts to Slack through another app, such as the IDE extension.

Slack adds the posting app's bot_id to these messages, and Hermes v1.1.2 drops anything
with a bot_id before it reads platforms.slack.extra.api_human_users. This plugin applies
that list first. Remove it once Hermes includes a fix for
https://github.com/NousResearch/hermes-agent/issues/173325
"""

from __future__ import annotations

import functools
import logging
from typing import Any

logger = logging.getLogger("gateway.slack_ide_posts")


def wire_slack(native: Any, adapter: Any) -> None:
    required = ("_event_declares_bot_sender", "_slack_api_human_users")
    missing = [name for name in required if not callable(getattr(adapter, name, None))]
    if missing:
        logger.warning("[slack-ide-posts] Slack adapter is missing %s; not installed", ", ".join(missing))
        return
    original = adapter._event_declares_bot_sender
    if getattr(original, "_slack_ide_posts", False):
        return

    @functools.wraps(original)
    def declares_bot_sender(event: dict) -> bool:
        if not original(event):
            return False
        user = event.get("user")
        profile = event.get("user_profile")
        own_ids = {adapter._bot_user_id, *adapter._team_bot_user_ids.values()}
        return (
            not user
            or user in own_ids
            or user not in adapter._slack_api_human_users()
            or event.get("subtype") == "bot_message"
            or (isinstance(profile, dict) and bool(profile.get("is_bot")))
        )

    declares_bot_sender._slack_ide_posts = True
    adapter._event_declares_bot_sender = declares_bot_sender
    logger.info("[slack-ide-posts] installed for %d user(s)", len(adapter._slack_api_human_users()))


def register(ctx) -> None:
    ctx.register_platform_handler("slack", wire_slack)
