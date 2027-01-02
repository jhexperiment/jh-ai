# Set Up Fallback Models

A fallback is a second provider and model that Hermes uses when the main one fails, for example on a rate limit or an outage. The conversation continues where it was.

Run the commands on your Mac from the repository root. The agent's container must be running. Pass `hermes` for the original install or an isolated agent's name, such as `modulo`.

Official reference: [Fallback Providers](https://hermes-agent.nousresearch.com/docs/user-guide/features/fallback-providers)

## 1. Add a fallback

```sh
pnpm hermes:agent:fallback:add hermes
```

This runs:

```sh
docker exec -it hermes hermes fallback add
```

Choose a provider, enter its credentials if asked, then choose a model. This is the same picker as the model wizard, but your main model stays the same.

Pick a different provider from your main one, so that an outage there does not affect both. Run the command again to add more. Hermes keeps them in the order you add them.

For a model server on your Mac, use `host.docker.internal` instead of `localhost` in the URL.

## 2. Check it

```sh
pnpm hermes:agent:fallback:check hermes
```

This runs:

```sh
docker exec -it hermes hermes fallback check
```

This checks the settings and credentials without calling the models. To also send one small request to each fallback, which may cost a little, add `--live`:

```sh
pnpm hermes:agent:fallback:check hermes --live
```

This runs:

```sh
docker exec -it hermes hermes fallback check --live
```

The command exits with an error if a fallback is not ready.

## 3. Restart the agent

Restart so that Slack uses the new list. This interrupts running chats.

```sh
pnpm hermes:agent:restart hermes
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

## Other profiles

Each profile has its own fallback list. Without `-p`, the commands use the agent's `default` profile. To use another one, add `-p` to any of the fallback commands:

```sh
pnpm hermes:agent:fallback:add hermes -p hermes-engineer
pnpm hermes:agent:fallback:check hermes -p hermes-engineer
```

These run:

```sh
docker exec -it hermes hermes -p hermes-engineer fallback add
docker exec -it hermes hermes -p hermes-engineer fallback check
```

The restart command is the same, because the profiles share a container.

## View or remove fallbacks

```sh
pnpm hermes:agent:fallback:list hermes
pnpm hermes:agent:fallback:remove hermes
pnpm hermes:agent:fallback:clear hermes
```

These run:

```sh
docker exec -it hermes hermes fallback list
docker exec -it hermes hermes fallback remove
docker exec -it hermes hermes fallback clear
```

`remove` lets you pick one entry. `clear` removes all of them after asking. Neither deletes the provider's credentials. Restart the agent afterward.

## How it behaves

- **When it switches:** after retries for rate limits and server errors, and immediately for failed logins or a missing model. A notice appears in the chat.
- **When it switches back:** normally on your next message. After a rate limit, Hermes may stay on the fallback until the limit resets.
- **Scheduled jobs:** jobs pinned to their own provider or model do not use the fallback list.
- **Cost:** each switch resends the whole conversation without the prompt cache, so long chats cost more. See [Reduce Costs](Reduce%20Costs.md).

The list is stored in the profile's `config.yaml`:

```yaml
fallback_providers:
  - provider: openrouter
    model: anthropic/claude-sonnet-4
```
