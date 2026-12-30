# Install Hermes Agent with Docker

This guide installs [Hermes Agent](https://hermesagent.com/) from the official image `nousresearch/hermes-agent`. The container is stateless. All configuration, API keys, sessions, skills, and memories live in `~/Projects/AI/.hermes` and are mounted at `/opt/data` inside the container.

Run the commands below from the repository root. Each Docker step has a matching `pnpm` script. The scripts manage the container through `docker/hermes/docker-compose.yml`.

Official references:

- [Docker setup](https://hermesagent.com/docs/user-guide/docker)
- [Installation overview](https://hermesagent.com/docs/getting-started/installation)
- [Docker Hub image](https://hub.docker.com/r/nousresearch/hermes-agent/)
- [Slack setup](https://hermesagent.com/docs/user-guide/messaging/slack)

## Prerequisites

- Docker Engine 24+ with the Compose plugin, or Docker Desktop
- Node.js and pnpm
- About 2 GB of free disk for the image, plus space for sessions and skills
- At least 1 GB of RAM (2–4 GB recommended). Browser tools need at least 2 GB
- An LLM provider account, or a [Nous Portal](https://hermesagent.com/) login

Confirm Docker is running:

```sh
pnpm hermes:docker:check
```

This runs:

```sh
docker version
docker compose version
```

If you are installing on a VPS, connect over SSH. Browser-based VPS consoles often mangle `:`, `@`, `=`, and `/`, which silently breaks `docker run` flags and pasted API keys.

## 1. Create a data directory

Hermes stores everything under one host directory. This install uses `~/Projects/AI/.hermes`.

```sh
pnpm hermes:init
```

This runs:

```sh
mkdir -p ~/Projects/AI/.hermes
```

On Docker Desktop for macOS, prefer a named volume if you later see SQLite WAL warnings (see [macOS bind mounts](#macos-bind-mounts)).

## 2. Pull the image

Use `latest` (same as `stable`) for production. Pin `X.Y.Z` when you need a fixed release. Use `main` only for development builds.

```sh
pnpm hermes:pull
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml pull hermes
```

The image is published for `amd64` and `arm64`.

## 3. Run first-time setup

Start the container interactively so the setup wizard can write API keys and config to the mounted data directory. You only need this once.

```sh
pnpm hermes:setup
```

This runs:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm hermes setup
```

The wizard prompts for provider keys and writes them to `~/Projects/AI/.hermes/.env`. If you use Nous Portal, run this once after setup:

```sh
pnpm hermes:setup:portal
```

This runs:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm hermes setup --portal
```

To configure a messaging platform (Telegram, Discord, Slack, WhatsApp, and so on) before starting the gateway:

```sh
pnpm hermes:gateway:setup
```

This runs:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm hermes gateway setup
```

Slack needs a Slack app, a bot token, and an app-level token before the gateway can chat. Follow [Optional: Slack](#optional-slack) after the gateway is running, or generate the Slack app first and paste the tokens during `pnpm hermes:gateway:setup`.

You can also pass keys as environment variables instead of writing them to `.env`. Direct `-e` values override `.env`:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm \
  -e ANTHROPIC_API_KEY="sk-ant-..." \
  -e OPENAI_API_KEY="sk-..." \
  hermes chat
```

A Cursor / Grok Build API key starts with `grok_` (legacy keys start with `crsr_`). That key is for Cursor agents and the SDK. Do not paste it into the xAI provider prompt. Finish this wizard with another provider, then start the gateway and install the Cursor provider as described after step 4.

## 4. Start the gateway

Run the container in the background as a persistent gateway. Port `8642` exposes the OpenAI-compatible API server and health endpoint.

```sh
pnpm hermes:start
```

This runs:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d hermes
```

Compose creates the `hermes` container, or starts and updates it if it already exists. If a `hermes` container from the old `docker run` setup is present, the script stops and removes it first. Your data in `~/Projects/AI/.hermes` is kept.

`shm_size: 1g` keeps Chromium working for browser tools. Inside the official image, `gateway run` is supervised: a crashed gateway is restarted without taking down the container.

`HERMES_UID` and `HERMES_GID` match the container user to the host owner of `~/Projects/AI/.hermes` so files stay readable on the host. `PUID` and `PGID` are aliases for those values. Use them on a NAS when the data path is a bind mount the container cannot `chown`.

## Optional: Cursor provider

Use this if you want Hermes to call models through a Cursor / Grok Build API key. These commands use the running `hermes` container when it exists. If setup has not started the gateway yet, they run a one-shot container against `~/Projects/AI/.hermes`.

```sh
pnpm hermes:cursor:plugin
pnpm hermes:cursor:auth
pnpm hermes:model
```

When the gateway is already running, these execute:

```sh
docker exec -it hermes hermes plugins install cursor-provider
docker exec -it hermes hermes auth add cursor
docker exec -it hermes hermes model
```

`pnpm hermes:cursor:auth` stores the key as `CURSOR_API_KEY`. Then pick provider `cursor` in the model wizard.

Cursor models such as `composer-2.5` and `auto` call tools through Cursor's native channel. Leave the Cursor plugin's native-tools switch on for this install by using a model name like `composer-2.5@native_tools=on`. Without that suffix, Composer often writes Cursor tool names such as `grep` into Slack instead of calling Hermes tools.

## Optional: local fetch and scrape MCPs

Hermes already has `web_search`, `web_extract`, and browser tools. Add the free local MCP servers when you want a dedicated fetcher and scraper that run inside the container:

- `fetch` — `uvx mcp-server-fetch`. Reads a URL as markdown. Static pages only.
- `playwright` — `npx @playwright/mcp@latest --headless`. Opens pages in Chromium, including JavaScript-rendered pages.

```sh
pnpm hermes:mcp:add
pnpm hermes:mcp:list
pnpm hermes:mcp:test
```

These commands use the running `hermes` container when it exists. If the gateway is not running, they use a one-shot container against `~/Projects/AI/.hermes`. `pnpm hermes:mcp:add` skips a server that is already configured, enables every discovered tool, and recycles Playwright after 15 minutes idle or 24 hours of lifetime.

When the gateway is already running, `pnpm hermes:mcp:add` executes:

```sh
printf 'Y\n' | docker exec -i hermes hermes mcp add fetch --command uvx --args mcp-server-fetch
printf 'Y\n' | docker exec -i hermes hermes mcp add playwright --command npx --args -y @playwright/mcp@latest --headless
docker exec hermes hermes config set mcp_servers.playwright.idle_timeout_seconds 900
docker exec hermes hermes config set mcp_servers.playwright.max_lifetime_seconds 86400
docker exec hermes hermes mcp test fetch
docker exec hermes hermes mcp test playwright
```

The first run downloads the Fetch and Playwright packages. Start a new Hermes session afterward, or run `/reload mcp` in an open session.

## Optional: Firecrawl extract backend

`web_search` can use DuckDuckGo with no API key. `web_extract` cannot. If no extract backend is set, Hermes may auto-detect DuckDuckGo and `web_extract` fails with a search-only backend error.

Set Firecrawl as the extract backend. Firecrawl can run keyless when it is selected explicitly:

```sh
pnpm hermes:web:extract:firecrawl
```

When the gateway is already running, this executes:

```sh
docker exec hermes hermes config set web.extract_backend firecrawl
docker exec hermes hermes config get web.extract_backend
```

Then restart the gateway:

```sh
pnpm hermes:restart
```

`web_search` stays on its current backend. Add `FIRECRAWL_API_KEY` to `~/Projects/AI/.hermes/.env` only if you want Firecrawl's keyed quota.

## 5. Verify the install

```sh
pnpm hermes:ps
pnpm hermes:logs
pnpm hermes:version
pnpm hermes:doctor
```

These run:

```sh
docker ps --filter name=hermes
docker logs --tail 50 hermes
docker exec hermes hermes --version
docker exec hermes hermes doctor
```

Open an interactive chat against the running data directory:

```sh
pnpm hermes:chat
```

This runs:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm hermes chat
```

Or attach to the already running container:

```sh
pnpm hermes:cli
```

This runs:

```sh
docker exec -it hermes /opt/hermes/.venv/bin/hermes
```

Gateway logs also persist on the host:

```sh
pnpm hermes:logs:file
```

This runs:

```sh
tail -F ~/Projects/AI/.hermes/logs/gateways/default/current
```

## Optional: Slack

Hermes talks to Slack over Socket Mode, so the container does not need a public URL. Slack needs two tokens:

| Token | Prefix | Where it comes from | Hermes variable |
| --- | --- | --- | --- |
| Bot User OAuth Token | `xoxb-` | **Install App** after granting bot scopes | `SLACK_BOT_TOKEN` |
| App-Level Token | `xapp-` | **Basic Information → App-Level Tokens**, scope `connections:write` | `SLACK_APP_TOKEN` |

An Incoming Webhook token is not a bot token. If `SLACK_BOT_TOKEN` only has the `incoming-webhook` scope, Slack will not deliver channel messages and the bot cannot reply.

Create the Slack app from the Hermes manifest. That declares the required scopes, event subscriptions, Socket Mode, Messages tab, and slash commands.

### 1. Generate the manifest

```sh
pnpm hermes:slack:manifest
```

This uses the running `hermes` container when it exists. Otherwise it runs a one-shot container against `~/Projects/AI/.hermes`. It writes `~/Projects/AI/.hermes/slack-manifest.json`.

When the gateway is already running, this executes:

```sh
docker exec hermes hermes slack manifest --agent-view --write
```

### 2. Create the Slack app

1. Open [https://api.slack.com/apps](https://api.slack.com/apps)
2. Click **Create New App** → **From an app manifest**
3. Pick the workspace, paste the contents of `~/Projects/AI/.hermes/slack-manifest.json`, then create the app
   If the app already exists, open **Features → App Manifest**, paste the same file, and save instead of creating a second app
4. Open **Settings → Socket Mode** and confirm Socket Mode is on
5. Open **Settings → Basic Information → App-Level Tokens**, generate a token with `connections:write`, and copy the `xapp-` value
6. Open **Features → App Home** and confirm **Messages Tab** is on, including the option that lets users send messages from that tab
7. Open **Install App**, install the app to the workspace, and copy the Bot User OAuth Token that starts with `xoxb-`

If you change scopes or event subscriptions later, reinstall the app. Slack issues a new `xoxb-` token after reinstall. Copy that new token into Hermes.

### 3. Copy your Slack member ID

Hermes allowlists Slack Member IDs, not display names.

1. In Slack, click your name or avatar
2. Open **View full profile**
3. Click the **⋮** menu
4. Choose **Copy member ID**

Member IDs look like `U01ABC2DEF3`.

To find a channel ID for the optional home channel, open the channel details, then **About**, and copy the ID at the bottom. Channel IDs look like `C01234567890`.

### 4. Save the tokens in Hermes

Add these lines to `~/Projects/AI/.hermes/.env`:

```sh
SLACK_BOT_TOKEN=xoxb-your-bot-token-here
SLACK_APP_TOKEN=xapp-your-app-token-here
SLACK_ALLOWED_USERS=U01ABC2DEF3
SLACK_HOME_CHANNEL=C01234567890
```

`SLACK_ALLOWED_USERS` is required. Without it, the gateway denies messages. `SLACK_HOME_CHANNEL` is optional and is the default destination for cron jobs and notifications.

You can also run the interactive wizard instead of editing `.env`:

```sh
pnpm hermes:gateway:setup
```

Choose Slack, then paste the `xoxb-` bot token, the `xapp-` app token, and your member ID. Do not paste the `xapp-` token into the bot-token prompt.

### 5. Restart the gateway

```sh
pnpm hermes:restart
```

If the gateway is not running yet:

```sh
pnpm hermes:start
```

Confirm Slack connected:

```sh
pnpm hermes:logs
pnpm hermes:status
```

Healthy logs include `Authenticated as @your-bot` and `Socket Mode connected`. `pnpm hermes:status` should show Slack as configured.

### 6. Talk to Hermes in Slack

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

### Slack scopes and events

The Hermes manifest already includes these. If you built the app by hand, add them yourself and reinstall.

Required bot scopes: `chat:write`, `app_mentions:read`, `channels:history`, `channels:read`, `groups:history`, `groups:read`, `im:history`, `im:read`, `im:write`, `mpim:history`, `mpim:read`, `users:read`, `files:read`, `files:write`.

Required bot events: `app_mention`, `message.channels`, `message.groups`, `message.im`, `message.mpim`.

## Docker Compose

`docker/hermes/docker-compose.yml` defines one service per Hermes agent. Each service uses the published image, keeps the default entrypoint, and mounts its own data directory at `/opt/data`. The `pnpm hermes:*` scripts act only on the `hermes` service. See [Agents](Agents.md) for additional isolated agents.

```yaml
name: hermes

# Shared settings for every Hermes service. Each service below is one
# isolated agent with its own container, data directory, ports, and network.
x-hermes: &hermes
  image: ${HERMES_IMAGE:-nousresearch/hermes-agent:latest}
  restart: unless-stopped
  shm_size: 1g
  command: ["gateway", "run"]
  environment: &hermes-env
    HERMES_UID: ${HERMES_UID:-10000}
    HERMES_GID: ${HERMES_GID:-10000}
    # Uncomment to forward keys from the host environment to every service:
    # ANTHROPIC_API_KEY: ${ANTHROPIC_API_KEY}
    # OPENAI_API_KEY: ${OPENAI_API_KEY}
  deploy:
    resources:
      limits:
        memory: 4G
        cpus: "2.0"

services:
  hermes:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}
    ports:
      - "127.0.0.1:8642:8642"
      - "127.0.0.1:9120:9120"
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}:/opt/data
    networks: [hermes]

  modulo:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}-modulo
    ports:
      - "127.0.0.1:8643:8642"
      - "127.0.0.1:9121:9120"
    environment:
      <<: *hermes-env
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-modulo-canton-app
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-modulo:/opt/data
      - type: bind
        source: ${HOME}/Projects/AI-modulo-canton-app
        target: /workspace/AI-modulo-canton-app
        bind:
          create_host_path: false
    networks: [modulo]

  tidy-little-nest:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}-tidy-little-nest
    ports:
      - "127.0.0.1:8644:8642"
      - "127.0.0.1:9122:9120"
    environment:
      <<: *hermes-env
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-tidy-little-nest
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-tidy-little-nest:/opt/data
      - type: bind
        source: ${HOME}/Projects/AI-tidy-little-nest
        target: /workspace/AI-tidy-little-nest
        bind:
          create_host_path: false
    networks: [tidy-little-nest]

networks:
  hermes:
  modulo:
  tidy-little-nest:
```

`pnpm hermes:compose:up` is an alias for `pnpm hermes:start`. Follow the Compose logs with:

```sh
pnpm hermes:compose:logs
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml logs -f hermes
```

If you run `docker compose` directly, export `HERMES_UID="$(id -u)"` and `HERMES_GID="$(id -g)"` first. Otherwise the file falls back to `10000`.

Keep the image entrypoint. Overriding `entrypoint:` skips s6-overlay, which owns volume setup, privilege drop, and zombie reaping.

## Move a project mount

The `modulo` service bind-mounts a host project into the container. Use this procedure to move that checkout from `~/Projects/modulo-canton-app-hermes` to `~/Projects/AI-modulo-canton-app`. Keep the host folder name and the container path the same, as the `tidy-little-nest` service already does.

See [Agents](Agents.md) for the `modulo` container and [Skills](Skills.md) for the project skill directory.

### 1. Stop the agent

```sh
pnpm hermes:agent:stop modulo
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml stop modulo
```

Stop the container before moving the directory so the agent is not writing files during the rename.

### 2. Move the checkout

```sh
mv ~/Projects/modulo-canton-app-hermes ~/Projects/AI-modulo-canton-app
```

The bind uses `create_host_path: false`. Create or move the destination first. Compose fails to start the service if that host path is missing.

### 3. Update the Compose service

In `docker/hermes/docker-compose.yml`, change the `modulo` bind and write-safe root:

```yaml
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-modulo-canton-app
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-modulo:/opt/data
      - type: bind
        source: ${HOME}/Projects/AI-modulo-canton-app
        target: /workspace/AI-modulo-canton-app
        bind:
          create_host_path: false
```

`HERMES_WRITE_SAFE_ROOT` has to include the new container path. File tools reject writes outside that list.

### 4. Update the agent config

Edit `~/Projects/AI/.hermes-modulo/config.yaml` so `terminal.cwd` and `skills.external_dirs` use the new container path:

```yaml
terminal:
  cwd: /workspace/AI-modulo-canton-app
skills:
  external_dirs:
    - /workspace/AI-modulo-canton-app/.cursor/skills
```

Do this while the container is stopped. After it is running, the same settings are:

```sh
pnpm hermes:agent:cli modulo config set terminal.cwd /workspace/AI-modulo-canton-app
pnpm hermes:agent:cli modulo config set skills.external_dirs '["/workspace/AI-modulo-canton-app/.cursor/skills"]'
```

### 5. Recreate the container

```sh
pnpm hermes:agent:start modulo
```

This runs:

```sh
export HERMES_UID="$(id -u)"
export HERMES_GID="$(id -g)"
docker compose -f docker/hermes/docker-compose.yml up -d modulo
```

`up -d` recreates the container when the Compose file changed, so the new bind and `HERMES_WRITE_SAFE_ROOT` take effect. If you updated `config.yaml` after the container was already running, restart it:

```sh
pnpm hermes:agent:restart modulo
```

### 6. Confirm the new paths

```sh
docker inspect hermes-modulo --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'
pnpm hermes:agent:cli modulo config get terminal.cwd
pnpm hermes:agent:cli modulo config get skills.external_dirs
```

The inspect output should include the host path ending in `AI-modulo-canton-app` mapped to `/workspace/AI-modulo-canton-app`. The two config values should use `/workspace/AI-modulo-canton-app`.

## Optional: Web UI

The image ships the Webapp (Hermes Desktop in a browser) on port `9120`, which the Compose file publishes on loopback. Enable it with:

```sh
pnpm hermes:webapp:enable
```

This writes the Webapp settings to `~/Projects/AI/.hermes/config.yaml`, recreates the container, and prints `http://localhost:9120`. It sets:

```yaml
webapp:
  enabled: true
  host: 0.0.0.0
  port: 9120
  public_url: "http://localhost:9120"
```

The equivalent Docker commands are:

```sh
docker exec hermes hermes config set webapp.enabled true
docker exec hermes hermes config set webapp.host 0.0.0.0
docker exec hermes hermes config set webapp.port 9120
docker exec hermes hermes config set webapp.public_url "http://localhost:9120"
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d --force-recreate hermes
```

If the Webapp is already enabled in config and you only need to recreate the container:

```sh
pnpm hermes:webapp:start
```

Inside a container, keep `host: 0.0.0.0`. The default `127.0.0.1` is the container loopback, which a published host port cannot reach.

A non-loopback Webapp requires a sign-in provider. For local use on this machine, set a username and password:

```sh
pnpm hermes:webapp:password
```

This prompts for a password, stores only a hash in `~/Projects/AI/.hermes/config.yaml`, and recreates the container. The default username is `admin`. Override it with `HERMES_WEBAPP_USER`.

This runs:

```sh
docker exec -it hermes hermes webapp password --username admin
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d --force-recreate hermes
```

Then open `http://localhost:9120` and sign in.

Nous Portal OAuth is the recommended option for remote access. It needs a Nous account, and `hermes webapp register` rejects a loopback URL such as `http://localhost:9120`. For LAN access:

```sh
pnpm hermes:webapp:auth
docker exec hermes hermes webapp register --lan
pnpm hermes:webapp:start
```

Do not expose port `9120` to the public internet without TLS and authentication. Prefer Cloudflare Tunnel, Tailscale Serve, or a reverse proxy.

The legacy dashboard (`HERMES_DASHBOARD=1`, port `9119`) is deprecated. Use the Webapp for new installs.

## Optional: OpenAI-compatible API

The API server is off until you enable it. To bind it beyond the container loopback, set a key of at least 8 characters:

```sh
pnpm hermes:api:start
```

This writes `API_SERVER_ENABLED=true`, `API_SERVER_HOST=0.0.0.0`, and a generated `API_SERVER_KEY` to `~/Projects/AI/.hermes/.env`, prints the key, and recreates the container:

```sh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d --force-recreate hermes
```

To reuse a key, set `API_SERVER_KEY` before running the script.

Bind published ports to `127.0.0.1` unless you understand the risk of opening them on the network.

## Optional: local model server

If Ollama or vLLM runs on the host:

- **macOS:** set `base_url` to `http://host.docker.internal:11434/v1` for Ollama, or `:8000/v1` for vLLM
- **Linux:** set `network_mode: host` on the service and use `http://127.0.0.1:11434/v1`. Remove the service's `ports` and `networks` entries when using host networking

Example `~/Projects/AI/.hermes/config.yaml` on macOS:

```yaml
model:
  provider: custom
  model: llama3
  base_url: http://host.docker.internal:11434/v1
  api_key: "none"
```

If the model server is another container, put both services on the same Docker network and use the container name as the hostname, for example `http://ollama:11434/v1`.

## Data directory layout

Mount `~/Projects/AI/.hermes` at `/opt/data`. Do not run two gateway containers against the same directory at the same time.

| Path | Contents |
| --- | --- |
| `.env` | API keys and secrets |
| `config.yaml` | Agent configuration |
| `SOUL.md` | Agent identity |
| `sessions/` | Conversation history |
| `memories/` | Persistent memory |
| `skills/` | Installed skills |
| `logs/` | Runtime logs |
| `state.db` | Session database |

Protect this directory. It contains credentials. Avoid making the tree world-readable. Do not commit `~/Projects/AI/.hermes/.env`, session databases, or other secrets.

## macOS bind mounts

Docker Desktop bind-mounts `~/Projects/AI/.hermes` through virtiofs. SQLite WAL mode can corrupt `state.db` on that mount when several processes write at once.

Current images create a fresh database in rollback (`DELETE`) journal mode on those mounts. If an existing database is still in WAL mode, stop Hermes and convert it once:

```sh
pnpm hermes:db:delete-journal
```

This runs:

```sh
docker stop hermes
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml \
  run --rm -T hermes \
  python3 -c "import sqlite3; print(sqlite3.connect('/opt/data/state.db').execute('PRAGMA journal_mode=DELETE').fetchone()[0])"
```

Then set this in `~/Projects/AI/.hermes/config.yaml` so a later start does not switch back to WAL:

```yaml
database:
  journal_mode: delete
```

Alternatively, store data on a named Docker volume:

```sh
pnpm hermes:volume:create
pnpm hermes:setup:volume
pnpm hermes:start:volume
```

These run:

```sh
docker volume create hermes-data
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml -f docker/hermes/docker-compose.volume.yml run --rm hermes setup
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml -f docker/hermes/docker-compose.volume.yml up -d hermes
```

Later `pnpm hermes:*` commands keep using the volume while that container exists. If you remove the container with `pnpm hermes:rm`, start it again with `pnpm hermes:start:volume`.

## Upgrade

Docker installs do not use `hermes update`. Pull a new image and recreate the container. The data directory is kept. The new image migrates `config.yaml` and `.env` and writes timestamped backups first.

```sh
pnpm hermes:upgrade
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml pull hermes
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d --force-recreate hermes
```

`pnpm hermes:compose:upgrade` does the same thing.

Set `HERMES_SKIP_CONFIG_MIGRATION=1` only if you need to inspect config before the new image rewrites it.

## Stop and uninstall

Stop the container and keep your data:

```sh
pnpm hermes:stop
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml stop hermes
```

Remove the container. Data in `~/Projects/AI/.hermes` remains:

```sh
pnpm hermes:rm
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml rm -sf hermes
```

Remove the image:

```sh
pnpm hermes:rmi
```

This runs:

```sh
docker rmi nousresearch/hermes-agent:latest
```

Delete local Hermes data only if you intend to wipe keys, sessions, and memory:

```sh
pnpm hermes:data:wipe
```

This runs:

```sh
rm -rf ~/Projects/AI/.hermes
mkdir -p ~/Projects/AI/.hermes
```

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Container exits immediately | Run `pnpm hermes:logs`. Finish the setup wizard so `.env` exists. Check for port conflicts on `8642` or `9120`. |
| `hermes` container is stopped | Run `pnpm hermes:start`. Compose starts the existing `hermes` service. |
| Permission denied on `~/Projects/AI/.hermes` | `pnpm hermes:start` already sets `HERMES_UID` / `HERMES_GID` to the host user. On a NAS, match the share owner. |
| Browser tools fail | Keep `shm_size: 1g` in `docker/hermes/docker-compose.yml`. Allocate at least 2 GB of memory. |
| Gateway stuck after a network drop | `pnpm hermes:restart`. `restart: unless-stopped` handles most transient failures. |
| `state.db` WAL warnings on Docker Desktop | Run `pnpm hermes:db:delete-journal`, or move data to a named volume. |
| No output in `docker logs` | Gateway file logs live at `~/Projects/AI/.hermes/logs/gateways/default/current`. Run `pnpm hermes:logs:file`. |
| Need the image version | `pnpm hermes:image:version` |
| Slack bot connects but never replies | Confirm `SLACK_BOT_TOKEN` is the `xoxb-` Bot User OAuth Token, not an Incoming Webhook token or the `xapp-` app token. Reinstall the Slack app after adding scopes, copy the new `xoxb-` token, then `pnpm hermes:restart`. |
| Slack works in DMs but not in channels | Subscribe to `message.channels` and `message.groups`, add `channels:history` and `groups:history`, reinstall the app, then `/invite` the bot and `@mention` it. |
| Slack DM says messaging is turned off | Enable the Messages Tab in the Slack app's **App Home** settings, then reinstall if Slack asks. |
| Slack ignores your messages | Set `SLACK_ALLOWED_USERS` to your Member ID (`U…`), not your display name, then restart the gateway. |
| Slack shows raw `grep`, `<tool_call>`, or `Tool not found` text | Cursor models need Hermes tools on the native channel. Set the model to `composer-2.5@native_tools=on` (or `auto@native_tools=on`), restart the gateway, then start a new Slack thread with `!new`. |
| `web_extract` fails with a DuckDuckGo search-only error | Run `pnpm hermes:web:extract:firecrawl`, then `pnpm hermes:restart`. |

Useful checks:

```sh
pnpm hermes:logs
pnpm hermes:stats
pnpm hermes:doctor
pnpm hermes:status
```

These run:

```sh
docker logs --tail 50 hermes
docker stats hermes
docker exec hermes hermes doctor
docker exec hermes hermes status --full
```

Restart a stuck gateway with:

```sh
pnpm hermes:restart
```

This runs:

```sh
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

## pnpm script reference

| Script | Docker / host command |
| --- | --- |
| `pnpm hermes:docker:check` | `docker version` and `docker compose version` |
| `pnpm hermes:init` | `mkdir -p ~/Projects/AI/.hermes` |
| `pnpm hermes:pull` | `docker compose -f docker/hermes/docker-compose.yml pull hermes` |
| `pnpm hermes:setup` | Interactive first-time setup |
| `pnpm hermes:setup:portal` | Nous Portal setup |
| `pnpm hermes:gateway:setup` | Messaging gateway setup |
| `pnpm hermes:start` | `docker compose -f docker/hermes/docker-compose.yml up -d hermes` |
| `pnpm hermes:ps` | `docker ps --filter name=^hermes$` |
| `pnpm hermes:logs` | `docker logs --tail 50 hermes` |
| `pnpm hermes:logs:follow` | `docker logs -f hermes` |
| `pnpm hermes:logs:file` | `tail -F ~/Projects/AI/.hermes/logs/gateways/default/current` |
| `pnpm hermes:version` | `docker exec hermes hermes --version` |
| `pnpm hermes:doctor` | `docker exec hermes hermes doctor` |
| `pnpm hermes:status` | `docker exec hermes hermes status --full` |
| `pnpm hermes:chat` | Interactive chat against `~/Projects/AI/.hermes` |
| `pnpm hermes:cli` | Attach the Hermes CLI in the running container |
| `pnpm hermes:cursor:plugin` | `docker exec -it hermes hermes plugins install cursor-provider` |
| `pnpm hermes:cursor:auth` | `docker exec -it hermes hermes auth add cursor` |
| `pnpm hermes:model` | `docker exec -it hermes hermes model` |
| `pnpm hermes:mcp:add` | Add the local `fetch` and `playwright` MCP servers |
| `pnpm hermes:mcp:list` | `docker exec hermes hermes mcp list` |
| `pnpm hermes:mcp:test` | Probe the `fetch` and `playwright` MCP servers |
| `pnpm hermes:web:extract:firecrawl` | Set `web.extract_backend` to `firecrawl` |
| `pnpm hermes:slack:manifest` | `docker exec hermes hermes slack manifest --agent-view --write` |
| `pnpm hermes:compose:up` | `docker compose -f docker/hermes/docker-compose.yml up -d hermes` |
| `pnpm hermes:compose:logs` | `docker compose -f docker/hermes/docker-compose.yml logs -f hermes` |
| `pnpm hermes:compose:pull` | `docker compose -f docker/hermes/docker-compose.yml pull hermes` |
| `pnpm hermes:compose:upgrade` | Pull and recreate the Compose service |
| `pnpm hermes:webapp:enable` | Enable the Webapp in config and recreate the container |
| `pnpm hermes:webapp:start` | Recreate the container |
| `pnpm hermes:webapp:password` | Set the Webapp username and password, then recreate the container |
| `pnpm hermes:webapp:auth` | `docker exec -it hermes hermes auth add nous` |
| `pnpm hermes:webapp:register` | Register the Webapp public URL |
| `pnpm hermes:api:start` | Enable the API server in `.env` and recreate the container |
| `pnpm hermes:db:delete-journal` | Convert `state.db` to `DELETE` journal mode |
| `pnpm hermes:volume:create` | `docker volume create hermes-data` |
| `pnpm hermes:setup:volume` | Setup against the named volume |
| `pnpm hermes:start:volume` | Start the gateway on the named volume |
| `pnpm hermes:upgrade` | Pull, remove, and recreate the gateway container |
| `pnpm hermes:stop` | `docker compose -f docker/hermes/docker-compose.yml stop hermes` |
| `pnpm hermes:restart` | `docker compose -f docker/hermes/docker-compose.yml restart hermes` |
| `pnpm hermes:rm` | `docker compose -f docker/hermes/docker-compose.yml rm -sf hermes` |
| `pnpm hermes:rmi` | `docker rmi nousresearch/hermes-agent:latest` |
| `pnpm hermes:data:wipe` | Reset `~/Projects/AI/.hermes` |
| `pnpm hermes:stats` | `docker stats hermes` |
| `pnpm hermes:image:version` | `docker run --rm nousresearch/hermes-agent:latest --version` |
