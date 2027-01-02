# Reduce Hermes API Costs

Ways to spend less on the Anthropic API, with the biggest expected savings first. None of these settings are applied yet.

Run the commands on your Mac from the repository root. The agent's container must be running. Pass `hermes` for the original install or an isolated agent's name, such as `modulo`.

## Where the money goes

Every model call resends the whole conversation. The prompt cache makes that cheap, until the cache expires or something misses it.

[Anthropic prices](https://platform.claude.com/docs/en/about-claude/pricing) per million tokens, read on January 2, 2027:

| Model | Cache read | Cache write (5 min / 1 hour) | Output |
| --- | --- | --- | --- |
| Opus 5.6 | $0.20 | $5 / $8 | $20 |
| Sonnet 5.6 | $0.10 | $2.50 / $4 | $10 |
| Haiku 5.5, prompt up to 100,000 tokens | $0.01 | $0.125 / $0.20 | $0.50 |
| Haiku 5.5, longer prompt | $0.05 | $0.625 / $1 | $2.50 |

For a 250,000-token Opus thread, the input for one call costs about $0.05 from the cache, or $1.25 to $2.00 when the cache has to be written again.

One Opus thread on January 2, 02:00 to 03:36 UTC, calculated from the logged calls:

| Part | Calls | Estimated cost |
| --- | --- | --- |
| Replies to you | 43 | $4.31 to $5.18 |
| Background reviews | 12 | $3.19 to $4.78 |

The reviews were over 40% of that total, because each one rewrote 77,000 to 249,000 tokens to the cache. The ranges cover both cache prices. This is one thread after the credits ran out, so it does not show what used them up. Approvals, titles, and compression are not included.

## Recommended settings

### 1. Run background reviews on Haiku

After some turns, Hermes rereads the chat to update its memory and skills. By default it uses the main model. A different model gets a short digest instead of the full chat.

```sh
pnpm hermes:agent:cli hermes config set auxiliary.background_review.provider anthropic
pnpm hermes:agent:cli hermes config set auxiliary.background_review.model claude-haiku-5-5
```

This runs:

```sh
docker exec -it hermes hermes config set auxiliary.background_review.provider anthropic
docker exec -it hermes hermes config set auxiliary.background_review.model claude-haiku-5-5
```

To turn off automatic reviews instead, set `auxiliary.background_review.enabled` to `false`. Hermes then learns only when you ask it to, or when you use `/refine`.

### 2. Compress long threads sooner

Compression starts at 50% of the context window. Opus has a 1,000,000-token window here, so that is 500,000 tokens. This lowers it to 200,000:

```sh
pnpm hermes:agent:cli hermes config set compression.threshold_tokens 200000
```

This runs:

```sh
docker exec -it hermes hermes config set compression.threshold_tokens 200000
```

It also lets Hermes compress an idle thread from about 100,000 tokens instead of 250,000. Compression replaces older messages with a summary, so some detail is lost. Raise the number if Hermes forgets things you still need.

### 3. Use cheaper models for side tasks

Summaries and chat titles also use the main model by default.

```sh
pnpm hermes:agent:cli hermes config set auxiliary.compression.provider anthropic
pnpm hermes:agent:cli hermes config set auxiliary.compression.model claude-sonnet-5-6
pnpm hermes:agent:cli hermes config set auxiliary.title_generation.provider anthropic
pnpm hermes:agent:cli hermes config set auxiliary.title_generation.model claude-haiku-5-5
```

This runs:

```sh
docker exec -it hermes hermes config set auxiliary.compression.provider anthropic
docker exec -it hermes hermes config set auxiliary.compression.model claude-sonnet-5-6
docker exec -it hermes hermes config set auxiliary.title_generation.provider anthropic
docker exec -it hermes hermes config set auxiliary.title_generation.model claude-haiku-5-5
```

Leave `auxiliary.approval` on the main model. It decides whether risky commands are safe to run.

### 4. Apply and check

Restarting interrupts running chats.

```sh
pnpm hermes:agent:restart hermes
pnpm hermes:agent:doctor hermes
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml restart hermes
docker exec hermes hermes doctor
```

`doctor` reports any side-task model it cannot use. Hermes falls back to the main model for those, so a mistake here costs money without stopping anything. Start a new Slack thread afterward.

## Optional settings

These can affect the quality of the work.

| Change | Setting | Effect |
| --- | --- | --- |
| Use Sonnet by default | `pnpm hermes:agent:model hermes` | Half the Opus price per token. Switch to Opus for hard tasks |
| Think less | `agent.reasoning_effort` = `low` (now `medium`) | Less output, which is the most expensive token type |
| Cheaper scheduled jobs | `cron.model_provider` = `anthropic`, `cron.model` = `claude-sonnet-5-6` | Applies to jobs without their own model |
| Cheaper subagents | `delegation.provider` = `anthropic`, `delegation.model` = `claude-sonnet-5-6` | Applies to all subagents |
| Cheaper Kanban card | Ask for a model when the card is created | Applies to that card only |

Except for the first and last rows, set them with `pnpm hermes:agent:cli hermes config set <setting> <value>`, then restart.

## Choose the model for each thread

Hermes does not pick a model from your first message. Choose it before you send the first message:

- Set the model at the start of a thread with `/model`. Switching later resends the whole thread without the cache.
- Set the default with the settings above. Cron jobs, subagents, and Kanban cards can each have their own model.

Use Haiku for summaries, titles, approval checks, and narrow tasks with clear instructions, such as searching or collecting facts. Use Opus for planning, debugging, design, long multi-step tool use, and anything where a wrong step costs more than the tokens.

This split is a judgment, not a measurement. Check Haiku's output on a real task before relying on it for work that matters.

Automatic routing by message content is not in the Hermes documentation, so it is not set up. It would need a custom gateway hook or plugin, which is not built.

## Habits in Slack

In a thread, type `!` instead of `/` before a command.

- **Start a new thread for each topic.** This is the most useful habit.
- **Run `/compress` before continuing a long thread**, or start a new one and paste in the key points.
- **Choose the model at the start.** Switching with `/model` in a long thread resends all of it without the cache.
- **Send related requests in one message.** Each message starts at least one more call.
- **Share only the relevant part of a log.** A large upload stays in the thread and is resent with every call.
- **Check the size** with `/context` or `/usage`.

## Limit the damage

- On the [Claude billing page](https://platform.claude.com/spending/billing), check your balance and whether credits reload automatically. Without automatic reload, prepaid credits are a hard limit.
- A [fallback model](Fallback%20Models.md) keeps Hermes working when credits run out, but switching in a long thread resends all of it, and the fallback provider also charges you.

## Not worth changing

- **Prompt caching:** leave it on, with `prompt_caching.cache_ttl` at `auto`.
- **Approvals:** turning them off saves little and removes a safety check.
- **`compression.proactive_prune_tokens`:** it rewrites the cache each time it runs. Use `threshold_tokens` first.
- **Skills and tools:** [turning off skills](Disable%20Skills.md) makes the fixed prompt smaller, but that prompt is only about 30,000 tokens, or less than $0.01 per cached Opus call.

## Other profiles

Each profile has its own settings. Repeat the commands for `hermes-engineer` by adding `-p`:

```sh
pnpm hermes:agent:cli hermes -p hermes-engineer config set auxiliary.background_review.provider anthropic
```

This runs:

```sh
docker exec -it hermes hermes -p hermes-engineer config set auxiliary.background_review.provider anthropic
```

## Measure the result

Create a report before the changes and again after a few days of normal use:

```sh
pnpm hermes:usage:report --days 7
```

This runs [`scripts/hermes-usage-report.sh`](../../scripts/hermes-usage-report.sh), which saves the version, settings, usage, jobs, cards, and recent log lines under `~/hermes-usage-report`. It removes lines that look like secrets, but read the files before sharing them.

Compare the cost with the Claude Console, which has the real charges. Hermes only estimates, and it has no prices for some sessions.

## Undo

Remove a setting to return to the default, then restart:

```sh
pnpm hermes:agent:cli hermes config unset compression.threshold_tokens
pnpm hermes:agent:restart hermes
```

This runs:

```sh
docker exec -it hermes hermes config unset compression.threshold_tokens
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

For `agent.reasoning_effort`, set it back to `medium` instead.

## What was checked

The settings come from the Hermes documentation in this repo. The commands have not been run, and the savings have not been measured.

- [Background review](https://hermesagent.com/docs/user-guide/features/memory)
- [Compression, caching, and side tasks](https://hermesagent.com/docs/user-guide/configuration)
- [Scheduled jobs](https://hermesagent.com/docs/user-guide/features/cron)
