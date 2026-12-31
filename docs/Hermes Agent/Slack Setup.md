# Connect a Hermes Agent to Slack

This guide creates a Slack app for a Hermes agent and connects the two. It covers the original `hermes` install and the isolated agents described in [Agents](Agents.md). Create a separate Slack app for each agent.

Run the commands below from the repository root. The agent examples use `modulo`. Replace it with your agent's name.

| | Original install | Isolated agent |
| --- | --- | --- |
| Container | `hermes` | `hermes-modulo` |
| Data directory | `~/Projects/AI/.hermes` | `~/Projects/AI/.hermes-modulo` |
| Scripts | `pnpm hermes:*` | `pnpm hermes:agent:* modulo` |

Hermes talks to Slack over Socket Mode, so the container does not need a public URL. Slack needs two tokens:

| Token | Prefix | Where it comes from | Hermes variable |
| --- | --- | --- | --- |
| Bot User OAuth Token | `xoxb-` | **Install App** after granting bot scopes | `SLACK_BOT_TOKEN` |
| App-Level Token | `xapp-` | **Basic Information → App-Level Tokens**, scope `connections:write` | `SLACK_APP_TOKEN` |

An Incoming Webhook token is not a bot token. If `SLACK_BOT_TOKEN` only has the `incoming-webhook` scope, Slack will not deliver channel messages and the bot cannot reply.

Official reference: [Slack setup](https://hermesagent.com/docs/user-guide/messaging/slack)

## 1. Generate the manifest

Create the Slack app from the Hermes manifest. That declares the required scopes, event subscriptions, Socket Mode, Messages tab, and slash commands.

### Original install

```sh
pnpm hermes:slack:manifest
```

This uses the running `hermes` container when it exists. Otherwise it runs a one-shot container against `~/Projects/AI/.hermes`. It writes `~/Projects/AI/.hermes/slack-manifest.json`.

When the gateway is already running, this executes:

```sh
docker exec hermes hermes slack manifest --agent-view --write
```

### Isolated agent

The agent's container must be running. Pass the name you want the bot to have in Slack:

```sh
pnpm hermes:agent:cli modulo slack manifest --agent-view --write --name "Modulo"
```

This writes `~/Projects/AI/.hermes-modulo/slack-manifest.json`.

`--name` sets both the Slack app name and the bot's display name. Hermes does not read the name from the container or profile, so without `--name` the manifest says "Hermes".

`pnpm hermes:agent:slack:manifest modulo` writes the same file but always uses the name "Hermes". It ignores extra arguments, including `--name`, and overwrites a manifest you generated with another name.

To set the app description as well, add `--description "Your description"`. The default is "Your Hermes agent on Slack".

## 2. Create the Slack app

1. Open [https://api.slack.com/apps](https://api.slack.com/apps)
2. Click **Create New App** → **From an app manifest**
3. Pick the workspace, paste the contents of the agent's `slack-manifest.json`, then create the app
   If the app already exists, open **Features → App Manifest**, paste the same file, and save instead of creating a second app
4. Open **Settings → Socket Mode** and confirm Socket Mode is on
5. Open **Settings → Basic Information → App-Level Tokens**, generate a token with `connections:write`, and copy the `xapp-` value
6. Open **Features → App Home** and confirm **Messages Tab** is on, including the option that lets users send messages from that tab
7. Open **Install App**, install the app to the workspace, and copy the Bot User OAuth Token that starts with `xoxb-`

If you change scopes or event subscriptions later, reinstall the app. Slack issues a new `xoxb-` token after reinstall. Copy that new token into Hermes.

## 3. Copy your Slack member ID

Hermes allowlists Slack Member IDs, not display names.

1. In Slack, click your name or avatar
2. Open **View full profile**
3. Click the **⋮** menu
4. Choose **Copy member ID**

Member IDs look like `U01ABC2DEF3`.

To find a channel ID for the optional home channel, open the channel details, then **About**, and copy the ID at the bottom. Channel IDs look like `C01234567890`.

## 4. Save the tokens in Hermes

Add these lines to the `.env` file in the agent's data directory, such as `~/Projects/AI/.hermes/.env` or `~/Projects/AI/.hermes-modulo/.env`:

```sh
SLACK_BOT_TOKEN=xoxb-your-bot-token-here
SLACK_APP_TOKEN=xapp-your-app-token-here
SLACK_ALLOWED_USERS=U01ABC2DEF3
SLACK_HOME_CHANNEL=C01234567890
```

`SLACK_ALLOWED_USERS` is required. Without it, the gateway denies messages. `SLACK_HOME_CHANNEL` is optional and is the default destination for cron jobs and notifications.

You can also run the interactive wizard instead of editing `.env`:

```sh
# Original install
pnpm hermes:gateway:setup

# Isolated agent
pnpm hermes:agent:cli modulo gateway setup
```

Choose Slack, then paste the `xoxb-` bot token, the `xapp-` app token, and your member ID. Do not paste the `xapp-` token into the bot-token prompt.

## 5. Restart the gateway

```sh
# Original install
pnpm hermes:restart

# Isolated agent
pnpm hermes:agent:restart modulo
```

If the gateway is not running yet:

```sh
# Original install
pnpm hermes:start

# Isolated agent
pnpm hermes:agent:start modulo
```

Confirm Slack connected:

```sh
# Original install
pnpm hermes:logs
pnpm hermes:status

# Isolated agent
pnpm hermes:agent:logs modulo
pnpm hermes:agent:status modulo
```

Healthy logs include `Authenticated as @your-bot` and `Socket Mode connected`. The status output should show Slack as configured.

## 6. Talk to Hermes in Slack

Keep the Docker container running while you chat.

**Direct message:** open a DM with the bot and send a normal message. DMs do not need an `@mention`.

**Channel:** invite the bot, then mention it:

```text
/invite @your-bot
@your-bot what can you do?
```

Hermes replies in a thread. After that, later replies in the same thread do not need another mention. Unmentioned channel messages are ignored.

The bot does not join channels on its own. Invite it to every channel where you want it to respond, including the home channel.

**Commands:** type `/` in Slack and pick a Hermes command such as `/help`, `/new`, `/status`, or `/stop`. Slack blocks slash commands inside threads. In a thread, use `!` instead: `!help`, `!new`, `!stop`.

See [Slack tips](../Slack/Tips.md) for working with threads and sessions, and [Slack Block Kit](../Slack/Block%20Kit.md) for richer replies.

## Rename an existing bot

If the bot shows up as "Hermes" instead of the agent's name:

1. Regenerate the manifest with `--name`, as shown in [step 1](#1-generate-the-manifest)
2. In the existing Slack app, open **Features → App Manifest**, paste the new file, and save
3. Reinstall the app if Slack prompts you. If the `xoxb-` token changes, update `.env` and restart the gateway
4. If the old name still appears, change the bot's display name under **Features → App Home**

## Slack scopes and events

The Hermes manifest already includes these. If you built the app by hand, add them yourself and reinstall.

Required bot scopes: `chat:write`, `app_mentions:read`, `channels:history`, `channels:read`, `groups:history`, `groups:read`, `im:history`, `im:read`, `im:write`, `mpim:history`, `mpim:read`, `users:read`, `files:read`, `files:write`.

Required bot events: `app_mention`, `message.channels`, `message.groups`, `message.im`, `message.mpim`.

## Troubleshooting

To restart the gateway, use `pnpm hermes:restart` for the original install or `pnpm hermes:agent:restart <name>` for an isolated agent.

| Problem | What to do |
| --- | --- |
| Bot is named "Hermes" instead of the agent's name | Follow [Rename an existing bot](#rename-an-existing-bot). |
| Slack bot connects but never replies | Confirm `SLACK_BOT_TOKEN` is the `xoxb-` Bot User OAuth Token, not an Incoming Webhook token or the `xapp-` app token. Reinstall the Slack app after adding scopes, copy the new `xoxb-` token, then restart the gateway. |
| Slack works in DMs but not in channels | Subscribe to `message.channels` and `message.groups`, add `channels:history` and `groups:history`, reinstall the app, then `/invite` the bot and `@mention` it. |
| Slack DM says messaging is turned off | Enable the Messages Tab in the Slack app's **App Home** settings, then reinstall if Slack asks. |
| Slack ignores your messages | Set `SLACK_ALLOWED_USERS` to your Member ID (`U…`), not your display name, then restart the gateway. |
| Slack shows raw `grep`, `<tool_call>`, or `Tool not found` text | Cursor models need Hermes tools on the native channel. Set the model to `composer-2.5@native_tools=on` (or `auto@native_tools=on`), restart the gateway, then start a new Slack thread with `!new`. |
