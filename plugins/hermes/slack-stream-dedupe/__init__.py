"""Clean up duplicate Slack messages left behind by Hermes streaming.

When a Slack stream breaks off, Hermes can post the whole answer again as a new
message. This plugin remembers the streaming previews of each reply and deletes
a preview once a newer message in the same reply starts with its text.
"""

from __future__ import annotations

import asyncio
import contextvars
import functools
import logging
import time
from collections import OrderedDict
from dataclasses import dataclass
from typing import Any

logger = logging.getLogger("gateway.slack_stream_dedupe")

# Previews shorter than this (after normalization) are too ambiguous to delete.
MIN_MATCH_CHARS = 20
# A preview untouched for this long is no longer considered part of a live reply.
PREVIEW_TTL_S = 10 * 60
# Without a shared reply id on both messages, only very recent previews match.
UNANCHORED_TTL_S = 2 * 60
MAX_PREVIEWS_PER_THREAD = 6
CLEANUP_TIMEOUT_S = 10.0

_inside_send: contextvars.ContextVar[bool] = contextvars.ContextVar(
    "slack_stream_dedupe_inside_send", default=False)


def normalize(text: str) -> str:
    """Keep only letters and digits, so Markdown, whitespace, backticks and the
    streaming cursor do not affect the comparison."""
    return "".join(ch for ch in (text or "").casefold() if ch.isalnum())


@dataclass
class Preview:
    message_id: str
    turn: str
    text: str
    prefix: str = ""
    native: bool = False
    draft_id: Any = None
    updated: float = 0.0

    def covered_by(self, new_text: str) -> bool:
        if len(self.text) < MIN_MATCH_CHARS:
            return False
        if self.prefix and not new_text.startswith(self.prefix):
            return False
        return new_text.startswith(self.text, len(self.prefix))


def _turn_id(metadata: dict, reply_to: Any = None) -> str:
    turn = metadata.get("reply_to_message_id") or reply_to
    return str(turn) if turn else ""


def _same_turn(preview: Preview, turn: str, now: float) -> bool:
    if preview.turn and turn:
        return preview.turn == turn
    return now - preview.updated <= UNANCHORED_TTL_S


def _ts(message_id: str) -> float:
    try:
        return float(message_id)
    except (TypeError, ValueError):
        return 0.0


def _message_id(result: Any) -> str:
    if not getattr(result, "success", False):
        return ""
    raw = getattr(result, "raw_response", None)
    if isinstance(raw, dict) and (raw.get("skipped") or raw.get("partial_overflow")):
        return ""
    message_id = getattr(result, "message_id", None)
    return str(message_id) if message_id else ""


class StreamDedupe:
    def __init__(self, adapter: Any):
        self.adapter = adapter
        self.send = adapter.send
        self.send_draft = adapter.send_draft
        self.edit_message = adapter.edit_message
        self.delete_message = adapter.delete_message
        self.threads: dict[tuple[str, str, str], list[Preview]] = {}
        self.deleted: OrderedDict[tuple[str, str], None] = OrderedDict()

    def install(self) -> None:
        adapter = self.adapter

        @functools.wraps(self.send)
        async def send(chat_id, content, reply_to=None, metadata=None):
            token = _inside_send.set(True)
            try:
                result = await self.send(chat_id, content, reply_to=reply_to, metadata=metadata)
            finally:
                _inside_send.reset(token)
            await self._safely(self._after_send(chat_id, content, reply_to, metadata, result))
            return result

        @functools.wraps(self.send_draft)
        async def send_draft(chat_id, draft_id, content, metadata=None):
            result = await self.send_draft(chat_id, draft_id, content, metadata=metadata)
            await self._safely(self._after_draft(chat_id, draft_id, content, metadata, result))
            return result

        @functools.wraps(self.edit_message)
        async def edit_message(chat_id, message_id, content, *, finalize=False, metadata=None):
            result = await self.edit_message(
                chat_id, message_id, content, finalize=finalize, metadata=metadata)
            if not _inside_send.get():
                await self._safely(self._after_edit(chat_id, message_id, content, finalize, result))
            return result

        @functools.wraps(self.delete_message)
        async def delete_message(chat_id, message_id):
            ident = (str(chat_id), str(message_id))
            if ident in self.deleted:
                return True
            deleted = await self.delete_message(chat_id, message_id)
            if deleted:
                self._forget(*ident)
            return deleted

        adapter.send = send
        adapter.send_draft = send_draft
        adapter.edit_message = edit_message
        adapter.delete_message = delete_message
        # Feed native streams the raw text so a temporary closing backtick
        # cannot break the append-only stream.
        adapter.DRAFT_STREAM_PREFIX_STABLE = True

    async def _safely(self, coro) -> None:
        try:
            await coro
        except Exception:
            logger.warning("[slack-stream-dedupe] cleanup failed", exc_info=True)

    def _key(self, chat_id: str, reply_to: Any, metadata: dict) -> tuple[str, str, str]:
        adapter = self.adapter
        team = adapter._metadata_team_id(metadata) or adapter.scope_id_for_chat(chat_id) or ""
        anchor = reply_to or metadata.get("reply_to_message_id")
        thread = adapter._resolve_thread_ts(anchor, metadata) or ""
        return (str(team), str(chat_id), str(thread))

    def _previews(self, key: tuple[str, str, str]) -> list[Preview]:
        now = time.monotonic()
        for other in list(self.threads):
            live = [p for p in self.threads[other] if now - p.updated <= PREVIEW_TTL_S]
            if live:
                self.threads[other] = live
            else:
                del self.threads[other]
        return self.threads.get(key, [])

    def _track(self, key: tuple[str, str, str], preview: Preview) -> None:
        previews = [p for p in self._previews(key)
                    if not (p.turn and preview.turn and p.turn != preview.turn)]
        previews.append(preview)
        self.threads[key] = previews[-MAX_PREVIEWS_PER_THREAD:]

    def _forget(self, chat_id: str, message_id: str) -> None:
        for key in list(self.threads):
            if key[1] != chat_id:
                continue
            kept = [p for p in self.threads[key] if p.message_id != message_id]
            if kept:
                self.threads[key] = kept
            else:
                del self.threads[key]

    def _find(self, chat_id: str, message_id: str):
        for key, previews in self.threads.items():
            if key[1] == chat_id:
                for preview in previews:
                    if preview.message_id == message_id:
                        return key, preview
        return None, None

    def _stream(self, chat_id: str, message_id: str):
        for key, stream in list((getattr(self.adapter, "_active_streams", None) or {}).items()):
            if str(key[1]) == str(chat_id) and str(stream.get("ts")) == message_id:
                return key, stream
        return None, None

    async def _after_draft(self, chat_id, draft_id, content, metadata, result) -> None:
        message_id = _message_id(result)
        if not message_id:
            return
        md = metadata or {}
        key = self._key(chat_id, None, md)
        turn = _turn_id(md)
        _, stream = self._stream(chat_id, message_id)
        full = (stream or {}).get("sent") or content or ""
        base = int((stream or {}).get("base") or 0)
        now = time.monotonic()

        _, existing = self._find(str(chat_id), message_id)
        if existing is not None:
            existing.prefix = normalize(full[:base])
            existing.text = normalize(full[base:])
            existing.updated = now
            if not base:
                await self._remove_covered(key, message_id, turn, existing.text)
            return

        text = normalize(full[base:])
        if not base:
            await self._remove_covered(key, message_id, turn, text)
        self._track(key, Preview(
            message_id=message_id, turn=turn, text=text, prefix=normalize(full[:base]),
            native=True, draft_id=draft_id, updated=now))

    async def _after_send(self, chat_id, content, reply_to, metadata, result) -> None:
        message_id = _message_id(result)
        if not message_id:
            return
        md = metadata or {}
        chat = str(chat_id)

        key, committed = self._find(chat, message_id)
        if committed is not None:
            # Hermes sealed this preview in place as the finished message.
            self._settle(key, committed)
            if not committed.prefix:
                await self._remove_covered(key, message_id, committed.turn, normalize(content))
            return

        if md.get("_interim_send") or md.get("non_conversational"):
            return
        is_preview = bool(md.get("expect_edits"))
        if not (is_preview or md.get("notify")):
            return

        key = self._key(chat_id, reply_to, md)
        turn = _turn_id(md, reply_to)
        text = normalize(content)
        await self._remove_covered(key, message_id, turn, text)
        if is_preview:
            self._track(key, Preview(
                message_id=message_id, turn=turn, text=text, updated=time.monotonic()))

    async def _after_edit(self, chat_id, message_id, content, finalize, result) -> None:
        if not _message_id(result):
            return
        key, preview = self._find(str(chat_id), str(message_id))
        if preview is None:
            return
        preview.text = normalize(content)
        preview.updated = time.monotonic()
        if finalize:
            self._settle(key, preview)
        if not preview.prefix:
            await self._remove_covered(key, preview.message_id, preview.turn, preview.text)

    def _settle(self, key, preview: Preview) -> None:
        """Stop tracking a preview that became a finished message."""
        kept = []
        for other in self.threads.get(key, []):
            same_draft = (preview.native and other.native and other.draft_id == preview.draft_id
                          and other.turn == preview.turn)
            if other is preview or same_draft:
                continue
            kept.append(other)
        if kept:
            self.threads[key] = kept
        else:
            self.threads.pop(key, None)

    async def _remove_covered(self, key, message_id: str, turn: str, text: str) -> None:
        now = time.monotonic()
        stale = [
            p for p in self._previews(key)
            if p.message_id != message_id
            and _ts(p.message_id) < _ts(message_id)
            and _same_turn(p, turn, now)
            and p.covered_by(text)
        ]
        for preview in stale:
            self._forget(key[1], preview.message_id)
            try:
                await asyncio.wait_for(self._delete(key, preview), CLEANUP_TIMEOUT_S)
            except Exception:
                logger.warning("[slack-stream-dedupe] could not delete preview %s",
                               preview.message_id, exc_info=True)

    async def _delete(self, key, preview: Preview) -> None:
        team, chat_id, thread = key
        if preview.native:
            stream_key, stream = self._stream(chat_id, preview.message_id)
            if stream is not None:
                self.adapter._active_streams.pop(stream_key, None)
            else:
                stream_key, stream = (team, chat_id, thread), {"ts": preview.message_id}
            await self.adapter._seal_stream(stream_key, stream)
        if await self.delete_message(chat_id, preview.message_id):
            self.deleted[(chat_id, preview.message_id)] = None
            while len(self.deleted) > 200:
                self.deleted.popitem(last=False)
            logger.info("[slack-stream-dedupe] deleted duplicate preview %s in %s",
                        preview.message_id, chat_id)
        else:
            logger.warning("[slack-stream-dedupe] Slack did not delete preview %s in %s",
                           preview.message_id, chat_id)


def wire_slack(native: Any, adapter: Any) -> None:
    required = ("send", "send_draft", "edit_message", "delete_message", "_resolve_thread_ts",
                "_metadata_team_id", "scope_id_for_chat", "_seal_stream")
    missing = [name for name in required if not callable(getattr(adapter, name, None))]
    if missing:
        logger.warning("[slack-stream-dedupe] Slack adapter is missing %s; not installed",
                       ", ".join(missing))
        return
    if getattr(adapter.send, "_slack_stream_dedupe", False):
        return
    StreamDedupe(adapter).install()
    adapter.send._slack_stream_dedupe = True


def register(ctx) -> None:
    ctx.register_platform_handler("slack", wire_slack)
