# Hermes Agent Modifications

Changes made to how Hermes Agent behaves in this setup. Each one is a plugin or setting that lives outside the Hermes image, so it survives image upgrades.

## Slack streaming duplicates

The `slack-stream-dedupe` plugin stops Hermes from posting a partial Slack reply and then posting the full answer again below it. Streaming stays on.

Installed on `hermes` and `hermes-modulo`. Written for Hermes v1.1.2.

### Problem

Hermes streams Slack replies with Slack's native streaming API, which can only append text to a message. When a stream update arrives in the middle of a code span, Hermes adds a temporary closing backtick. The next update no longer starts with the text already sent, so Hermes abandons the stream. The partial message stays in the thread and the full answer is posted as a new message.

The same kind of leftover can happen when a stream update fails, when the final answer is formatted differently from what was streamed, or when Hermes resends a whole answer after an edit fails.

### What the plugin changes

- **Prevents the code-span failure.** It sets `DRAFT_STREAM_PREFIX_STABLE` on the Slack adapter, so Hermes sends the raw text to the native stream without temporary closing backticks.
- **Cleans up leftover previews.** It wraps the Slack adapter's `send`, `send_draft`, `edit_message`, and `delete_message` methods and remembers each streaming preview of the current reply. When a newer message in that reply starts with a preview's text, it deletes the preview.

The comparison uses only letters and digits, so Markdown, backticks, whitespace, and the streaming cursor do not matter.

### Safeguards

- A preview is only matched against messages in the same thread and the same reply.
- Previews shorter than 20 letters and digits are never deleted.
- Status messages and other mid-turn notices cannot trigger a deletion.
- A preview that Hermes finishes in place, such as a preamble before a tool call, is no longer tracked.
- If Hermes sends only the rest of a long answer after an edit fails, the preview stays because it is still the start of the answer.
- Previews are forgotten after 10 minutes without an update.
- A cleanup error is logged and does not stop the reply from being delivered.

### Files

| Path | Purpose |
| --- | --- |
| `plugins/hermes/slack-stream-dedupe` | Plugin source |
| `plugins/hermes/tests/test_slack_stream_dedupe.py` | Test that runs the plugin against Hermes's Slack code with a simulated Slack connection |
| `scripts/hermes-plugin.sh` | Installs a plugin from `plugins/hermes` into the Hermes services |

Each agent runs its own copy from `~/Projects/AI/.hermes/plugins/slack-stream-dedupe` or `~/Projects/AI/.hermes-modulo/plugins/slack-stream-dedupe`. The plugin is enabled under `plugins.enabled` in each agent's `config.yaml`.

### Install or update

After editing the plugin, copy it to every Hermes service, enable it, and restart the agents:

```sh
pnpm hermes:slack:dedupe
```

Name a service to install it on only one agent:

```sh
pnpm hermes:slack:dedupe modulo
```

### Check that it works

The gateway log shows when the plugin is attached to Slack and each preview it deletes:

```sh
grep slack-stream-dedupe ~/Projects/AI/.hermes/logs/gateway.log
grep slack-stream-dedupe ~/Projects/AI/.hermes-modulo/logs/gateway.log
```

To run the test inside the `hermes` container:

```sh
docker cp plugins/hermes hermes:/tmp/hermes-plugins
docker exec -e HERMES_HOME=/tmp/hermes-plugins/home hermes \
  python /tmp/hermes-plugins/tests/test_slack_stream_dedupe.py /tmp/hermes-plugins/slack-stream-dedupe
docker exec hermes rm -rf /tmp/hermes-plugins
```

Run this test after upgrading Hermes. The plugin relies on internal Slack adapter methods, and it turns itself off with a warning in the log if any of them are missing.

### Remove

```sh
docker exec hermes hermes plugins disable slack-stream-dedupe
pnpm hermes:restart

pnpm hermes:agent:cli modulo plugins disable slack-stream-dedupe
pnpm hermes:agent:restart modulo
```

Remove the plugin once a Hermes release fixes these duplicates.
