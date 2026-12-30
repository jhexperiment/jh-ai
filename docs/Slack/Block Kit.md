# Slack Block Kit

Hermes renders Slack replies as Block Kit when `platforms.slack.extra.rich_blocks` is on. This is a config setting, so each agent needs it enabled in its own `config.yaml`. Skills and memory only remind the agent to format replies in a way that uses it.

| Setting | What it does |
| --- | --- |
| `platforms.slack.extra.rich_blocks` | Renders replies as Block Kit blocks, including headers, nested lists, and native tables |
| `platforms.slack.extra.native_task_cards` | Shows live tool calls as Slack task cards |
| `streaming.enabled` | Streams replies as they are written. Block Kit is applied to the finished message |
| `platform_hints.slack.append` | Tells the agent that tables work in Slack |

Official reference: [Slack setup](https://hermesagent.com/docs/user-guide/messaging/slack)

## Compare two agents

Check the settings on the original `hermes` agent and on `hermes-modulo`:

```sh
docker exec hermes hermes config get platforms.slack.extra
docker exec hermes-modulo hermes config get platforms.slack.extra
docker exec hermes hermes config get streaming.enabled
docker exec hermes-modulo hermes config get streaming.enabled
docker exec hermes hermes config get platform_hints.slack
docker exec hermes-modulo hermes config get platform_hints.slack
```

`Config key not set` means the Slack setting is off.

Then compare the skills and look for Block Kit notes in skills and memory:

```sh
diff -rq ~/Projects/AI/.hermes/skills ~/Projects/AI/.hermes-modulo/skills
grep -ri "block kit" ~/Projects/AI/.hermes/skills ~/Projects/AI/.hermes/memories
grep -ri "block kit" ~/Projects/AI/.hermes-modulo/skills ~/Projects/AI/.hermes-modulo/memories
```

The original agent keeps a Block Kit note in its `hermes-agent` skill and in `memories/MEMORY.md`.

## Enable it on another agent

```sh
pnpm hermes:agent:cli modulo config set platforms.slack.extra.rich_blocks true
pnpm hermes:agent:cli modulo config set platforms.slack.extra.native_task_cards true
pnpm hermes:agent:cli modulo config set streaming.enabled true
pnpm hermes:agent:cli modulo config set platform_hints.slack.append "Block Kit rich blocks are enabled for this Slack workspace, so the no-tables advice above does not apply. Markdown pipe tables are rendered as native Slack tables. Use Markdown tables and structured layouts for comparisons, key-value summaries, and tabular results."
pnpm hermes:agent:restart modulo
```

`platform_hints.slack.append` is needed because Hermes's built-in Slack instructions say that tables are not supported. Enabling `rich_blocks` changes how replies are rendered but leaves those instructions in place, so without this the agent avoids tables.

For the original `hermes` agent, set the same hint and restart it:

```sh
docker exec hermes hermes config set platform_hints.slack.append "Block Kit rich blocks are enabled for this Slack workspace, so the no-tables advice above does not apply. Markdown pipe tables are rendered as native Slack tables. Use Markdown tables and structured layouts for comparisons, key-value summaries, and tabular results."
pnpm hermes:restart
```

If the agent has already saved a memory saying that Slack does not support tables, start a new thread and send:

```text
Replace your saved Slack formatting preference. Block Kit is enabled, so Markdown pipe tables render as native Slack tables. Use them where they fit.
```

Ask the agent for a table in a new Slack thread. Threads that were already open may keep showing plain text tables. Tables larger than Slack's limits fall back to monospace text.

Avoid copying the whole `hermes-agent` skill or `MEMORY.md` from the original agent. Both contain details that only apply to that agent.

## Duplicate streaming messages

The `slack-stream-dedupe` plugin prevents and cleans up duplicate streaming messages. See [Hermes Agent Modifications](../Hermes%20Agent/Modifications.md#slack-streaming-duplicates).
