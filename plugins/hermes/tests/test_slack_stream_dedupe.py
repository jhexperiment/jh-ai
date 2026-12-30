"""Exercise slack-stream-dedupe against the real Hermes Slack adapter.

Run inside the Hermes container:
    python test_slack_stream_dedupe.py /opt/data/plugins/slack-stream-dedupe
"""

import asyncio
import importlib.util
import logging
import sys
import types

sys.path.insert(0, "/opt/hermes")

from gateway.config import PlatformConfig
from gateway.stream_consumer import GatewayStreamConsumer, StreamConsumerConfig
from plugins.platforms.slack.adapter import SlackAdapter

spec = importlib.util.spec_from_file_location("slack_stream_dedupe", f"{sys.argv[1]}/__init__.py")
plugin = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = plugin
spec.loader.exec_module(plugin)

warnings = []


class Collect(logging.Handler):
    def emit(self, record):
        warnings.append(record.getMessage())


logging.getLogger().handlers.clear()
logging.getLogger().addHandler(logging.NullHandler())
plugin.logger.addHandler(Collect(logging.WARNING))

CHAT, TEAM, THREAD, USER_MSG = "C123", "T123", "100.000001", "100.000002"
META = {"thread_id": THREAD, "slack_team_id": TEAM, "scope_id": TEAM, "user_id": "U1"}
ANSWER = (
    "Here is what I found while looking into the duplicate messages. "
    "The setting you want is `compression.progress_notices: false` in the config file. "
    + "This keeps the progress notices quiet while the reply is being written. " * 6
)


class SlackError(Exception):
    def __init__(self, code):
        super().__init__(code)
        self.response = {"ok": False, "error": code}


class FakeSlack:
    def __init__(self):
        self.messages = {}
        self.streaming = set()
        self.calls = []
        self.counter = 0
        self.fail_append = None
        self.update_limit = 4000

    def _new(self, text):
        self.counter += 1
        ts = f"200.{self.counter:06d}"
        self.messages[ts] = text
        return {"ok": True, "ts": ts, "channel": CHAT}

    async def chat_postMessage(self, **kw):
        self.calls.append("post")
        return self._new(kw.get("text", ""))

    async def chat_update(self, **kw):
        self.calls.append("update")
        if len(kw.get("text", "")) > self.update_limit:
            raise SlackError("msg_too_long")
        self.messages[kw["ts"]] = kw.get("text", "")
        return {"ok": True, "ts": kw["ts"]}

    async def chat_delete(self, **kw):
        self.calls.append("delete")
        if kw["ts"] in self.streaming:
            raise SlackError("cant_delete_message")
        if kw["ts"] not in self.messages:
            raise SlackError("message_not_found")
        del self.messages[kw["ts"]]
        return {"ok": True}

    async def chat_startStream(self, **kw):
        self.calls.append("start")
        result = self._new(kw.get("markdown_text", ""))
        self.streaming.add(result["ts"])
        return result

    async def chat_appendStream(self, **kw):
        self.calls.append("append")
        if self.fail_append:
            code, self.fail_append = self.fail_append, None
            if code == "message_not_in_streaming_state":
                self.streaming.discard(kw["ts"])
            raise SlackError(code)
        self.messages[kw["ts"]] += kw.get("markdown_text", "")
        return {"ok": True, "ts": kw["ts"]}

    async def chat_stopStream(self, **kw):
        self.calls.append("stop")
        if kw["ts"] not in self.streaming:
            raise SlackError("message_not_in_streaming_state")
        self.streaming.discard(kw["ts"])
        self.messages[kw["ts"]] += kw.get("markdown_text", "")
        return {"ok": True, "ts": kw["ts"]}

    def __getattr__(self, name):
        async def noop(**kw):
            return {"ok": True}
        return noop


def make_adapter(dedupe=True):
    adapter = SlackAdapter(PlatformConfig(enabled=True, token="xoxb-test",
                                          extra={"rich_blocks": True}))
    slack = FakeSlack()
    adapter._app = types.SimpleNamespace(client=slack)
    adapter._team_clients[TEAM] = slack
    adapter._channel_team[CHAT] = TEAM
    if dedupe:
        plugin.wire_slack(adapter._app, adapter)
    return adapter, slack


async def run_turn(adapter, parts, *, final=None, transport="auto", before=None, meta=META,
                   user_msg=USER_MSG):
    config = StreamConsumerConfig(edit_interval=0.0, buffer_threshold=1, cursor=" ▉",
                                  transport=transport, chat_type="group")
    consumer = GatewayStreamConsumer(adapter=adapter, chat_id=CHAT, config=config,
                                     metadata=dict(meta), initial_reply_to_id=user_msg)
    task = asyncio.create_task(consumer.run())
    text = ""
    for i, part in enumerate(parts):
        if before:
            before(i)
        if part is None:
            consumer.on_segment_break()
            text = ""
        else:
            text += part
            consumer.on_delta(part)
        await asyncio.sleep(0.15)
    final = text if final is None else final
    consumer.finish(final)
    await asyncio.wait_for(task, 15)
    if not consumer.final_response_sent:
        gateway_meta = {"thread_id": meta["thread_id"], "slack_team_id": TEAM, "notify": True}
        await adapter.send(chat_id=CHAT, content=final, reply_to=user_msg, metadata=gateway_meta)
    return consumer


def split(text, *cuts):
    points = [0, *cuts, len(text)]
    return [text[a:b] for a, b in zip(points, points[1:])]


CODE_CUT = ANSWER.index("progress_notices") + 5
PARTS = split(ANSWER, 40, CODE_CUT, CODE_CUT + 80)


async def test_code_span_no_longer_breaks_stream():
    adapter, slack = make_adapter(dedupe=False)
    await run_turn(adapter, PARTS)
    assert len(slack.messages) == 2, slack.calls

    adapter, slack = make_adapter()
    await run_turn(adapter, PARTS)
    assert len(slack.messages) == 1, slack.calls
    assert "post" not in slack.calls, slack.calls


async def test_prefix_mismatch_is_cleaned_up():
    adapter, slack = make_adapter()
    adapter.DRAFT_STREAM_PREFIX_STABLE = False
    await run_turn(adapter, PARTS)
    assert "post" in slack.calls and "delete" in slack.calls, slack.calls
    assert len(slack.messages) == 1, slack.calls


async def test_failed_append_is_cleaned_up():
    adapter, slack = make_adapter()

    def before(i):
        if i == 2:
            slack.fail_append = "internal_error"

    await run_turn(adapter, PARTS, before=before)
    assert "delete" in slack.calls, slack.calls
    assert len(slack.messages) == 1, slack.calls


async def test_rewritten_final_is_cleaned_up():
    adapter, slack = make_adapter()
    final = ANSWER.replace("Here is", "**Here is**")
    await run_turn(adapter, PARTS[:2], final=final)
    assert "delete" in slack.calls, slack.calls
    assert len(slack.messages) == 1, slack.calls


async def test_long_edit_failure():
    long_answer = "".join(f"Line {i} of a long answer about streaming behavior.\n" for i in range(120))

    # Hermes sends only the unseen tail, so the preview must stay.
    adapter, slack = make_adapter()
    await run_turn(adapter, split(long_answer, 200, 1000), transport="edit")
    assert len(slack.messages) == 2, slack.calls
    assert "delete" not in slack.calls, slack.calls

    # A restyled final makes Hermes resend the whole answer.
    final = long_answer.replace("Line 0", "**Line 0**", 1)
    adapter, slack = make_adapter(dedupe=False)
    await run_turn(adapter, split(long_answer, 200, 1000), final=final, transport="edit")
    baseline = len(slack.messages)
    adapter, slack = make_adapter()
    await run_turn(adapter, split(long_answer, 200, 1000), final=final, transport="edit")
    assert len(slack.messages) == 1, (baseline, slack.calls)


async def test_segments_and_unrelated_messages_survive():
    adapter, slack = make_adapter()
    preamble = "Let me check the configuration for that setting first."
    await run_turn(adapter, [preamble, None, *PARTS])
    assert len(slack.messages) == 2, slack.calls
    assert "delete" not in slack.calls, slack.calls

    adapter, slack = make_adapter()
    await run_turn(adapter, [preamble, None, *PARTS], transport="edit")
    assert len(slack.messages) == 2, slack.calls
    assert "delete" not in slack.calls, slack.calls


async def test_other_turns_and_short_previews_survive():
    adapter, slack = make_adapter()
    draft_meta = {**META, "reply_to_message_id": USER_MSG}
    final_meta = {"thread_id": THREAD, "slack_team_id": TEAM, "notify": True}

    await adapter.send_draft(chat_id=CHAT, draft_id=1, content="Short", metadata=draft_meta)
    await adapter.send_draft(chat_id=CHAT, draft_id=1, content="Other", metadata=draft_meta)
    await adapter.send(chat_id=CHAT, content="Short answer follows here.", reply_to=USER_MSG,
                       metadata=final_meta)
    assert "delete" not in slack.calls

    await adapter.send_draft(chat_id=CHAT, draft_id=2, content=ANSWER[:80], metadata=draft_meta)
    await adapter.send_draft(chat_id=CHAT, draft_id=2, content="changed", metadata=draft_meta)
    await adapter.send(chat_id=CHAT, content=ANSWER, reply_to="100.000009", metadata=final_meta)
    await adapter.send(chat_id=CHAT, content=ANSWER, metadata={**final_meta, "_interim_send": True})
    await adapter.send(chat_id=CHAT, content=ANSWER, metadata=dict(META))
    assert "delete" not in slack.calls, slack.calls

    await adapter.send(chat_id=CHAT, content=ANSWER, reply_to=USER_MSG, metadata=final_meta)
    assert slack.calls.count("delete") == 1, slack.calls


async def test_reopened_stream():
    adapter, slack = make_adapter()

    def before(i):
        if i == 1:
            slack.fail_append = "message_not_in_streaming_state"

    await run_turn(adapter, PARTS, before=before)
    assert len(slack.messages) == 2, slack.calls
    assert "delete" not in slack.calls, slack.calls

    adapter, slack = make_adapter()
    draft_meta = {**META, "reply_to_message_id": USER_MSG}
    await adapter.send_draft(chat_id=CHAT, draft_id=1, content=ANSWER[:60], metadata=draft_meta)
    slack.fail_append = "message_not_in_streaming_state"
    await adapter.send_draft(chat_id=CHAT, draft_id=1, content=ANSWER[:200], metadata=draft_meta)
    await adapter.send_draft(chat_id=CHAT, draft_id=1, content="changed", metadata=draft_meta)
    result = await adapter.send(chat_id=CHAT, content=ANSWER, reply_to=USER_MSG,
                                metadata={"thread_id": THREAD, "slack_team_id": TEAM, "notify": True})
    assert list(slack.messages) == [result.message_id], slack.calls


async def test_open_stream_is_sealed_before_delete():
    adapter, slack = make_adapter()
    draft_meta = {**META, "reply_to_message_id": USER_MSG}
    await adapter.send_draft(chat_id=CHAT, draft_id=1, content=ANSWER[:80], metadata=draft_meta)
    await adapter.send(chat_id=CHAT, content=ANSWER[:120] + " ▉", reply_to=USER_MSG,
                       metadata={**draft_meta, "expect_edits": True})
    assert len(slack.messages) == 1 and not adapter._active_streams, slack.calls


async def main():
    tests = [v for k, v in globals().items() if k.startswith("test_")]
    failed = 0
    for test in tests:
        try:
            warnings.clear()
            await test()
            assert not warnings, warnings
            print(f"ok   {test.__name__}")
        except Exception as exc:
            failed += 1
            print(f"FAIL {test.__name__}: {exc!r}")
    sys.exit(1 if failed else 0)


asyncio.run(main())
