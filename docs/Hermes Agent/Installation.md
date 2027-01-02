# Install Hermes Agent with Docker

This guide installs [Hermes Agent](https://hermesagent.com/) from the official image `nousresearch/hermes-agent`. The container is stateless. All configuration, API keys, sessions, skills, and memories live in `~/Projects/AI/.hermes` and are mounted at `/opt/data` inside the container.

Run the commands below from the repository root. Each Docker and sandbox step has a matching `pnpm` script. The scripts manage the container through `docker/hermes/docker-compose.yml`.

Official references:

- [Docker setup](https://hermesagent.com/docs/user-guide/docker)
- [Installation overview](https://hermesagent.com/docs/getting-started/installation)
- [Docker Hub image](https://hub.docker.com/r/nousresearch/hermes-agent/)

## Contents

- [Prerequisites](#prerequisites)
- [1. Create a data directory](#1-create-a-data-directory)
- [2. Pull the image](#2-pull-the-image)
- [3. Run first-time setup](#3-run-first-time-setup)
- [4. Start the gateway](#4-start-the-gateway)
- [Optional: Cursor provider](#optional-cursor-provider)
- [Optional: Fallback model](#optional-fallback-model)
- [Optional: local fetch and scrape MCPs](#optional-local-fetch-and-scrape-mcps)
- [Optional: Firecrawl extract backend](#optional-firecrawl-extract-backend)
- [5. Verify the install](#5-verify-the-install)
- [Optional: Slack](#optional-slack)
- [Docker Compose](#docker-compose)
- [Move a project mount](#move-a-project-mount)
- [Optional: Run commands in a sandbox VM](#optional-run-commands-in-a-sandbox-vm)
  - [One sandbox per agent](#one-sandbox-per-agent)
  - [VM files](#vm-files)
  - [Path A: New agent](#path-a-new-agent)
  - [Path B: Existing agent](#path-b-existing-agent)
  - [Sandbox steps](#sandbox-steps)
  - [Give the sandbox a project](#give-the-sandbox-a-project)
  - [Block .git in mounted projects](#block-git-in-mounted-projects)
  - [Restart a sandbox](#restart-a-sandbox)
  - [Move the old 3d-printing sandbox](#move-the-old-3d-printing-sandbox)
  - [Profiles in the original container](#profiles-in-the-original-container)
    - [Create a locked profile](#create-a-locked-profile)
    - [Keep new profiles off Kanban](#keep-new-profiles-off-kanban)
    - [Sandbox a profile](#sandbox-a-profile)
  - [Undo the sandbox](#undo-the-sandbox)
- [Optional: Web UI](#optional-web-ui)
- [Optional: OpenAI-compatible API](#optional-openai-compatible-api)
- [Optional: local model server](#optional-local-model-server)
- [Data directory layout](#data-directory-layout)
- [macOS bind mounts](#macos-bind-mounts)
- [Upgrade](#upgrade)
- [Stop and uninstall](#stop-and-uninstall)
- [Troubleshooting](#troubleshooting)
- [pnpm script reference](#pnpm-script-reference)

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

Slack needs a Slack app, a bot token, and an app-level token before the gateway can chat. Follow [Slack Setup](Slack%20Setup.md) after the gateway is running, or generate the Slack app first and paste the tokens during `pnpm hermes:gateway:setup`.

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

## Optional: Fallback model

To switch to another provider and model when the main one fails, start the gateway and follow [Fallback Models](Fallback%20Models.md).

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

See [Slack Setup](Slack%20Setup.md) to create the Slack app, save its tokens, and connect the gateway.

## Docker Compose

`docker/hermes/docker-compose.yml` defines one service per Hermes agent. Each service uses the published image, keeps the default entrypoint, and mounts its own data directory at `/opt/data`. The `pnpm hermes:*` scripts act only on the `hermes` service. See [Docker](Docker.md) for additional isolated agents.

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
    environment:
      <<: *hermes-env
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/jh-ai:/home/agent
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}:/opt/data
      - type: bind
        source: ${HOME}/Projects/jh-ai
        target: /workspace/jh-ai
        bind:
          create_host_path: false
    networks: [hermes]

  modulo:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}-modulo
    ports:
      - "127.0.0.1:8643:8642"
      - "127.0.0.1:9121:9120"
    environment:
      <<: *hermes-env
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-modulo-canton-app:/home/agent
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
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-tidy-little-nest:/home/agent
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-tidy-little-nest:/opt/data
      - type: bind
        source: ${HOME}/Projects/AI-tidy-little-nest
        target: /workspace/AI-tidy-little-nest
        bind:
          create_host_path: false
    networks: [tidy-little-nest]

  3d-printing:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}-3d-printing
    ports:
      - "127.0.0.1:8645:8642"
      - "127.0.0.1:9123:9120"
    environment:
      <<: *hermes-env
      HERMES_WRITE_SAFE_ROOT: /opt/data:/home/agent
      # With the project mount below, use this instead:
      # HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-3d-printing:/home/agent
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-3d-printing:/opt/data
      # - type: bind
      #   source: ${HOME}/Projects/AI-3d-printing
      #   target: /workspace/AI-3d-printing
      #   bind:
      #     create_host_path: false
    networks: [3d-printing]

networks:
  hermes:
  modulo:
  tidy-little-nest:
  3d-printing:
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

See [Docker](Docker.md) for the `modulo` container and [Skills](Skills.md) for the project skill directory.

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

## Optional: Run commands in a sandbox VM

By default the agent's shell runs inside its Hermes container as the `hermes` user, so a hijacked agent can read `/opt/data/.env`. This setup keeps Hermes in Docker and sends its terminal, file, and `execute_code` calls over SSH to a separate machine that holds no Hermes secrets.

- [New agent](#path-a-new-agent): create the agent, then sandbox it before connecting Slack.
- [Existing agent](#path-b-existing-agent): check what depends on the container first, then switch.

Both paths use the same [sandbox steps](#sandbox-steps).

What this does not cover:

- `browser_exec`, plugins, and local MCP servers still run in the Hermes container, next to the keys. Turn off any you do not need.
- The sandbox has internet access. Anything you put in it can be read and sent out by the agent.
- OrbStack isolated machines share one Linux kernel with your containers. For a full VM boundary, use a VM with its own kernel and no shared folders, skip the `orb` commands, and use that VM's address in the later steps.

The `docker` terminal backend is not used here because it would need the host's Docker socket mounted into the Hermes container.

Official references:

- [Hermes SSH backend](https://hermesagent.com/docs/user-guide/configuration#ssh-backend)
- [OrbStack isolated machines](https://docs.orbstack.dev/machines/isolated)

### One sandbox per agent

Give every agent its own sandbox, with its own SSH key and only its own projects. Do not reuse a sandbox for a second agent: separate Linux users on one machine still share its network, installed packages, and mounted projects.

The one exception is a team of profiles that work on the same project in the same container. They share their agent's sandbox. See [Team](Team.md#one-sandbox-for-the-team).

| Agent | Hermes container | Sandbox | Project |
| --- | --- | --- | --- |
| `hermes` | `hermes` | `hermes-sandbox` | `~/Projects/jh-ai` |
| `modulo` | `hermes-modulo` | `hermes-sandbox-modulo` | `~/Projects/AI-modulo-canton-app` |
| `tidy-little-nest` | `hermes-tidy-little-nest` | `hermes-sandbox-tidy-little-nest` | `~/Projects/AI-tidy-little-nest` |
| `3d-printing` | `hermes-3d-printing` | `hermes-sandbox-3d-printing` | None yet |

Name the sandbox for any new agent `hermes-sandbox-<name>`. The Linux user is `agent` in every sandbox. The SSH key is `/opt/data/sandbox_key` in each agent's own container. All agents use the same commands, for example `pnpm hermes:sandbox:create 3d-printing`.

`3d-printing` used to be a profile inside the `hermes` container. If you made its sandbox then, see [Move the old 3d-printing sandbox](#move-the-old-3d-printing-sandbox). For agents that are still profiles, see [Profiles in the original container](#profiles-in-the-original-container).

### VM files

Each VM can have a file in `vms/` that sets its limits and what to install. `vms/_defaults.yml` applies to every VM that has a file. In `vms/<vm-name>.yml`, single values replace the defaults and lists are added to them:

```yaml
machine:
  memory: 4G
  cpus: 2
  disk: 64G
cloud_init:
  packages:
    - jq
```

- `machine` accepts `distro`, `memory`, `cpus`, `disk` and, for ordinary VMs only, `isolated`. A VM without limits shares OrbStack's global limits.
- `cloud_init` is ordinary [cloud-config](https://docs.cloud-init.io/en/latest/reference/examples.html). Despite its name, it also works for local VMs, and it is what installs packages here. It runs as root, and only when the VM is created.
- Mounts do not go here. A sandbox gets them from `docker/hermes/docker-compose.yml`. See [Give the sandbox a project](#give-the-sandbox-a-project).
- Never put secrets in these files. They are committed to Git.

**Review `vms/` and `docker/hermes/docker-compose.yml` before you run `create` or `mount`.** An agent that can write to `jh-ai` can edit both, and so choose what the next VM runs as root and which of your folders a sandbox can change. Check with `git diff vms/ docker/hermes/`, and `git status vms/` for new files.

Creating a VM from a file needs `yq` on your Mac:

```sh
brew install yq
```

**Hermes sandboxes.** `pnpm hermes:sandbox:create` uses `vms/<sandbox>.yml` if it exists. Without that file it creates a plain Ubuntu sandbox and does not need `yq`. No other sandbox command reads the file. It cannot turn off isolation, and the firewall is always installed.

**Ordinary VMs.** To add one called `my-vm`, create `vms/my-vm.yml` with at least a comment in it, then run:

```sh
pnpm vm:create my-vm
```

This runs, with any limits you set and the merged `cloud_init` settings in a temporary file:

```sh
orb create --memory 4G --cpus 2 --disk 64G -c "$user_data" ubuntu my-vm
orb -m my-vm -u root cloud-init status --wait --long
```

An ordinary VM can read and change your Mac's files. Set `isolated: true` under `machine` to prevent that. It does not get the [sandbox firewall](#sandbox-firewall).

**Existing VMs.** Editing a file does not change a VM that already exists. Install packages in it by hand, as root:

```sh
orb -m my-vm -u root sh -c 'apt-get update && apt-get install -y git'
```

Change limits with `orb config set`. Memory is in MiB and disk is in bytes:

```sh
orb config set machine.my-vm.memory_mib 4096
orb config set machine.my-vm.cpu 2
orb config set machine.my-vm.disk_bytes 68719476736
```

### Path A: New agent

1. Follow steps 0 to 3 in [Docker](Docker.md), or its [empty directory alternative](Docker.md#alternative-start-from-an-empty-directory). Do not connect Slack yet.
2. Follow the [sandbox steps](#sandbox-steps) below.
3. Finish the remaining steps in [Docker](Docker.md), including [Slack](Slack%20Setup.md).

If you created the profile with `--clone`, it may have copied another agent's sandbox settings. Step 5 replaces them.

### Path B: Existing agent

After the switch, commands can no longer see `/opt/data` or the container's `/workspace` mounts. Check these first:

- **Projects:** mount or clone each project the agent works on into the sandbox. See [Give the sandbox a project](#give-the-sandbox-a-project). The `hermes` service uses `~/Projects/jh-ai`, `modulo` uses `~/Projects/AI-modulo-canton-app`, and `tidy-little-nest` uses `~/Projects/AI-tidy-little-nest`. Keep the container mounts too, because Hermes loads `AGENTS.md` and project skills from there.
- **Scheduled jobs:** list them with `pnpm hermes:agent:cli modulo cron list`. A job whose agent reads or writes files under `/opt/data` needs those files moved to the sandbox and its prompt or skill updated.
- **Skill scripts:** file sync is off in step 5, so scripts bundled with skills are not in the sandbox. The skill instructions still load.
- **GitHub access:** the credential helper and key from [GitHub App access](Github.md) stay in the container, so `git push` stops working from the agent's shell. Do not copy the key into the sandbox. Push from your Mac, or use a separate credential limited to one repository.
- **Tools and files:** install any command-line tools the agent needs in the sandbox, and copy over work files it keeps outside its projects.

Then follow the [sandbox steps](#sandbox-steps). The agent keeps its config, memories, sessions, and Slack connection.

### Sandbox steps

Run these on your Mac from the repository root. The examples use `modulo`. For another agent, pass its name from the [table above](#one-sandbox-per-agent). Repeat all the steps for each agent. The container must be running. The scripts read the container, sandbox name, and project mounts from `docker/hermes/docker-compose.yml`.

#### 1. Create the sandbox

```sh
pnpm hermes:sandbox:create modulo
```

This runs:

```sh
orb config set machines.expose_ports_to_lan false
orb create --isolated -c "$user_data" \
  --mount "$HOME/Projects/AI-modulo-canton-app:/workspace/AI-modulo-canton-app" \
  ubuntu hermes-sandbox-modulo
docker exec -u hermes hermes-modulo ssh-keygen -R hermes-sandbox-modulo.orb.local
orb -m hermes-sandbox-modulo -u root cloud-init status --wait --long
```

`$user_data` is a temporary file with the `cloud_init` settings from the sandbox's [VM file](#vm-files). Limits set there are passed too. `ssh-keygen -R` clears the SSH host key saved from an earlier sandbox with the same name. The last command waits until the packages are installed. If cloud-init fails, the script stops before it installs the firewall and prints how to read the log.

The agent can read and change everything in a mounted project, including any `.env` files in it.

It then installs the [firewall](#sandbox-firewall) and restarts the sandbox.

To create the sandbox without a project mount:

```sh
pnpm hermes:sandbox:create modulo --no-mount
```

This runs:

```sh
orb config set machines.expose_ports_to_lan false
orb create --isolated -c "$user_data" ubuntu hermes-sandbox-modulo
docker exec -u hermes hermes-modulo ssh-keygen -R hermes-sandbox-modulo.orb.local
orb -m hermes-sandbox-modulo -u root cloud-init status --wait --long
```

`--isolated` keeps the rest of your Mac's files out. `machines.expose_ports_to_lan false` keeps the sandbox's SSH server off your local network. That setting applies to all OrbStack machines.

##### Sandbox firewall

OrbStack's `--isolate-network` option is not used, because it also blocks SSH from the Hermes container. Instead, `create` installs a firewall inside the sandbox:

- **Allowed:** replies to connections that Hermes opens, DNS, and the IPv4 internet.
- **Blocked:** new connections to your Mac, other containers and machines, your local network, and all IPv6 addresses.

The agent has no `sudo`, so it cannot change the rules. Anyone who gains root in the sandbox can, which makes this weaker than a block outside the sandbox. SSH does not start if the firewall fails to load.

To add the firewall to an existing sandbox, or repair it:

```sh
pnpm hermes:sandbox:firewall modulo
```

This writes the rules to `/etc/hermes-sandbox.nft` in the sandbox, loads them at every start, turns `isolate_network` off, and restarts the sandbox. It then checks that the sandbox can reach the internet but not OrbStack's SSH port on your Mac. If the Mac is still reachable, it stops the sandbox.

#### 2. Create an SSH key

```sh
pnpm hermes:sandbox:key modulo
```

This runs:

```sh
docker exec -u hermes hermes-modulo ssh-keygen -t ed25519 -N "" -f /opt/data/sandbox_key
docker exec -u hermes hermes-modulo cat /opt/data/sandbox_key.pub
```

The private key stays in the agent's data directory. If the key already exists, the script reuses it and prints the public key.

#### 3. Add the sandbox user

```sh
pnpm hermes:sandbox:user modulo
```

This runs:

```sh
docker exec -u hermes hermes-modulo cat /opt/data/sandbox_key.pub |
  orb -m hermes-sandbox-modulo -u root sh -c '
    apt-get update && apt-get install -y openssh-server
    echo "PasswordAuthentication no" > /etc/ssh/sshd_config.d/00-hermes.conf
    useradd -m -s /bin/bash agent
    mkdir -p /home/agent/.ssh
    cat > /home/agent/.ssh/authorized_keys
    chown -R agent:agent /home/agent/.ssh
    chmod 700 /home/agent /home/agent/.ssh
    chmod 600 /home/agent/.ssh/authorized_keys
    systemctl enable ssh
    systemctl restart ssh
  '
```

The user has no `sudo`. Install packages for the agent from a root shell:

```sh
orb -m hermes-sandbox-modulo -u root
```

#### 4. Test the connection

```sh
pnpm hermes:sandbox:test modulo
```

This runs:

```sh
docker exec -u hermes hermes-modulo ssh -i /opt/data/sandbox_key \
  -o StrictHostKeyChecking=accept-new \
  agent@hermes-sandbox-modulo.orb.local 'hostname; whoami'
docker exec -u hermes hermes-modulo ssh -i /opt/data/sandbox_key \
  agent@hermes-sandbox-modulo.orb.local \
  'f=/workspace/AI-modulo-canton-app/.sandbox-test; touch "$f" && rm "$f" && echo writable'
```

Continue only if this prints the sandbox name, `agent`, and a `writable` line for each project. The test fails if a project is missing from the sandbox. If you created the sandbox with `--no-mount` and have not cloned the project, pass `--no-mount` here too. If the test fails, see [Troubleshooting](#troubleshooting).

#### 5. Switch the agent

```sh
pnpm hermes:sandbox:switch modulo
```

This runs:

```sh
docker exec -u hermes hermes-modulo ssh -i /opt/data/sandbox_key \
  -o StrictHostKeyChecking=accept-new \
  agent@hermes-sandbox-modulo.orb.local 'hostname; whoami'
docker exec hermes-modulo hermes config set TERMINAL_SSH_HOST hermes-sandbox-modulo.orb.local
docker exec hermes-modulo hermes config set TERMINAL_SSH_USER agent
docker exec hermes-modulo hermes config set TERMINAL_SSH_KEY /opt/data/sandbox_key
docker exec hermes-modulo hermes config set terminal.ssh_sync_files false
docker exec hermes-modulo hermes config set terminal.ssh_passthrough_env false
docker exec hermes-modulo hermes config set terminal.backend ssh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d modulo
docker compose -f docker/hermes/docker-compose.yml restart modulo
```

The script refuses to switch if the [firewall](#sandbox-firewall) is not working.

If the service sets `HERMES_WRITE_SAFE_ROOT` in `docker/hermes/docker-compose.yml`, the script adds `/home/agent` first. Otherwise the file tools refuse to write in the sandbox home:

```yaml
      HERMES_WRITE_SAFE_ROOT: /opt/data:/workspace/AI-modulo-canton-app:/home/agent
```

If the service does not set it, the image's default allows only `/opt/data`. The script still switches, but ends with a warning that gives the line to add. Every service in this repo sets it.

- `ssh_sync_files false` stops Hermes copying skills and credential files to the sandbox, and stops the sandbox changing them.
- `ssh_passthrough_env false` stops Hermes forwarding environment variables to it.
- `start` applies the Compose change, and `restart` loads the new settings if Compose had nothing to change.

If `terminal.cwd` is set to a project path, that path must also exist in the sandbox. Mounting the project at the same path in step 1 takes care of this.

#### 6. Verify

```sh
pnpm hermes:sandbox:verify modulo
```

This runs:

```sh
docker exec hermes-modulo hermes doctor
docker exec hermes-modulo hermes config get terminal.backend
docker exec hermes-modulo hermes config get TERMINAL_SSH_HOST
docker exec hermes-modulo hermes config get TERMINAL_SSH_USER
docker exec -u hermes hermes-modulo ssh -i /opt/data/sandbox_key \
  agent@hermes-sandbox-modulo.orb.local 'hostname; whoami'
docker exec -u hermes hermes-modulo ssh -i /opt/data/sandbox_key \
  agent@hermes-sandbox-modulo.orb.local 'ls /opt/data/.env'
```

`hermes doctor` often lists issues that have nothing to do with the sandbox, such as missing optional keys. The results that matter are under `Sandbox checks` at the end. The script stops if the agent is not configured to use this sandbox, or if the firewall is not working. Then start a new chat with the agent and ask it to run:

```sh
hostname; whoami; ls /opt/data/.env
```

Expect the sandbox name, `agent`, and `No such file or directory`. For an existing agent, also run one of its scheduled jobs and one normal project task.

### Give the sandbox a project

Commands in the sandbox see only what you put there. There are two ways to add a project. In both, use the same path as in the Hermes container, so `terminal.cwd` and `HERMES_WRITE_SAFE_ROOT` keep working, and keep the container mount so Hermes can still load `AGENTS.md` and project skills.

| | Mount | Clone |
| --- | --- | --- |
| Files | Your live checkout on the Mac | A separate copy in the sandbox |
| Changes reach you | Immediately | Through Git |
| Risk | The agent can plant code that later runs on your Mac, for example in `.git/hooks` or `package.json` scripts. [Blocking `.git`](#block-git-in-mounted-projects) closes only the first | Nothing reaches your Mac until you pull it |
| Best for | Working on the same files together | Agents that read untrusted content or run unknown code |

**Mount.** For a new sandbox, `pnpm hermes:sandbox:create` mounts the agent's project from `docker/hermes/docker-compose.yml`. To add a project, give the service a bind mount there and add its path to `HERMES_WRITE_SAFE_ROOT`, then run `pnpm hermes:agent:start modulo`. To apply the Compose mounts to an existing sandbox:

```sh
pnpm hermes:sandbox:mount modulo
```

This runs:

```sh
orb config set "machine.hermes-sandbox-modulo.mounts" "$HOME/Projects/AI-modulo-canton-app:/workspace/AI-modulo-canton-app"
orb restart hermes-sandbox-modulo
```

Mount only project folders, not `~/Projects`. The script does not check the folder for you. Then run `pnpm hermes:sandbox:test modulo`. Review the agent's changes before running project scripts on your Mac.

Also [block `.git`](#block-git-in-mounted-projects), unless the agent needs Git in the sandbox.

**Clone.** Use this in a sandbox without mounts, created with `--no-mount`. Create the folder from your Mac. Its path comes from the agent's project in `docker/hermes/docker-compose.yml`:

```sh
pnpm hermes:sandbox:clone modulo
```

This runs:

```sh
orb -m hermes-sandbox-modulo -u root install -d -o agent -g agent /workspace/AI-modulo-canton-app
```

If the sandbox has no `git`, [install it as root](#vm-files). Then have the agent clone the repository into that folder. For a private repository, use a credential limited to that repository, because the agent can read it. Hermes loads `AGENTS.md` from the container's checkout, so keep that one up to date.

**Dependencies.** Install the project's tools, such as Node.js and `pnpm`, in the sandbox. Packages installed on macOS can contain binaries that do not run on Linux. With a mount, both systems share `node_modules`, so installing on one can break the other. A clone avoids this.

### Block .git in mounted projects

An agent that can write to `.git` in a mounted project can add a hook, or a command in `.git/config` such as `core.fsmonitor`. Git then runs it on your Mac as you, and `git diff` does not show it.

The block covers every `.git` of the project in the sandbox with something empty that the agent cannot open. The agent has no `sudo`, so it cannot remove the covers. Git on your Mac works as before. The block is off until you turn it on.

| `.git` in the project | What `block` does |
| --- | --- |
| The project's own `.git` folder | Covers it with an empty, read-only folder |
| The `.git` file of a submodule, such as `packages/openclaw/.git`, at any depth | Covers it with an empty file, if it points inside the project's own `.git` |
| The `.git` file of a linked worktree inside the project | The same as for a submodule |
| The `.git` folder of a separate repository inside the project | Covers it like the project's own, and prints a warning the first time, because an agent may have created it |
| A `.git` file that points anywhere else, or a `.git` symlink | Stops, names it, and changes nothing. This includes submodules of a separate repository inside the project, and worktrees of another repository. Move them out of the project |

`block` also pins the folders between the project and each covered `.git`, such as `packages` and `packages/openclaw`. Otherwise the agent could rename `packages/openclaw` and put a new one in its place.

**What it does not cover:**

- **Git in the sandbox.** Git does not work in that project there while the block is on. Commit from your Mac, or give the agent chosen Git actions through [Git Access](Git%20Access.md).
- **Other files that run on your Mac.** The agent can still edit `package.json`, `scripts/` and the rest of the project. Review `git diff` before you run anything. Only a clone closes this.
- **A new `.git` in another folder.** The agent can still create one. Git on your Mac uses it only if something runs Git in that folder, but some editors scan subfolders for repositories by themselves. `check` reports it but cannot prevent it.
- **The Hermes container.** It has its own mount of the project, where plugins, `browser_exec` and local MCP servers run.
- **Root in the sandbox.** Root can remove the block.
- **Changes on your Mac.** After you add, move or remove a submodule, or replace a `.git`, run `block` again. Until then the new `.git` is not covered.

**Side effects of pinning:** in the sandbox, pinned folders cannot be renamed or deleted. Moving a file into or out of one copies it, and hard links across it fail. Work inside the folders is not affected.

#### Turn it on

The project must be [mounted](#give-the-sandbox-a-project) and the [sandbox user](#3-add-the-sandbox-user) must exist.

1. Install the block:

    ```sh
    pnpm hermes:sandbox:git:block modulo
    ```

2. Restart the sandbox once, because programs that were already running may still have `.git` open. This stops anything the agent is running there. It also [checks](#check-it) the block.

    ```sh
    pnpm hermes:sandbox:restart modulo
    ```

`block` covers every project of the agent that is mounted from your Mac. You can run it again at any time, and you need to after you add a project. It changes nothing and stops if no project is mounted, or if a mounted project has no `.git` folder. Paths can contain spaces, but not tabs or newlines. Clones are skipped, because they need their own `.git`. It also replaces `hide-jh-ai-git.service` if you added that by hand.

**To update an older block** that covers only the top-level `.git`, do the same two steps. The old cover stays in place during the update. If the update fails, the script puts the old version back.

For one project without submodules, `block` does the same as this:

```sh
orb -m hermes-sandbox-modulo -u root sh -c '
  cat > /etc/systemd/system/hermes-sandbox-git-block.service <<"UNIT"
[Unit]
Description=Hide .git of projects mounted from the Mac
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/bin/mount -t tmpfs -o ro,mode=000 hermes-git-block /workspace/AI-modulo-canton-app/.git
ExecStop=/usr/bin/umount /workspace/AI-modulo-canton-app/.git

[Install]
WantedBy=sysinit.target
UNIT
  systemctl daemon-reload
  systemctl start hermes-sandbox-git-block
'
orb -m hermes-sandbox-modulo -u agent ls /workspace/AI-modulo-canton-app/.git
orb -m hermes-sandbox-modulo -u root sh -c '
  mkdir -p /etc/systemd/system/ssh.service.d
  cat > /etc/systemd/system/ssh.service.d/hermes-git-block.conf <<"DROPIN"
[Unit]
Requires=hermes-sandbox-git-block.service
After=hermes-sandbox-git-block.service
DROPIN
  systemctl daemon-reload
  systemctl enable hermes-sandbox-git-block
'
```

The `ls` must say `Permission denied`. SSH is made to depend on the block only after that test, so a failed install cannot lock you out. If a step fails on a first install, the script removes the block again.

For a submodule, these mounts are added:

```sh
cd /workspace/jh-ai
for dir in packages packages/openclaw; do
  mount --rbind "$dir" "$dir"
  mount --make-private "$dir"
  mount --make-shared "$dir"
done
mount -o bind,ro /etc/hermes-sandbox-git-block.empty packages/openclaw/.git
```

The script's own service runs a small helper, `/usr/local/sbin/hermes-sandbox-git-block`, instead of `mount`. It reads the projects from `/etc/hermes-sandbox-git-block.conf` and every other `.git` from `/etc/hermes-sandbox-git-block.nested`. It never covers anything twice, and skips projects that are no longer mounted from your Mac.

#### Check it

```sh
pnpm hermes:sandbox:git:check modulo
```

This runs the following, with a few more tests, and changes nothing except starting the sandbox if it is stopped:

```sh
orb -m hermes-sandbox-modulo -u root systemctl is-active hermes-sandbox-git-block
orb -m hermes-sandbox-modulo -u root systemctl is-enabled hermes-sandbox-git-block
orb -m hermes-sandbox-modulo -u root systemctl show ssh.service -p Requires
orb -m hermes-sandbox-modulo -u agent ls /workspace/AI-modulo-canton-app/.git
orb -m hermes-sandbox-modulo -u root find /workspace/AI-modulo-canton-app -iname .git -prune
orb -m hermes-sandbox-modulo -u root cat /etc/hermes-sandbox-git-block.nested
```

It searches the whole project, so it can take a while with a large `node_modules`. It fails if SSH does not wait for the block, and for each of these:

| Message | What to do |
| --- | --- |
| `NOT BLOCKED`, `it is new since you last ran block` | If you added it, run `block` again. If not, an agent may have: delete it on your Mac, and do not run Git or open an editor in that folder first |
| `NOT BLOCKED`, `it does not point inside` or `it changed between a file and a folder` | An agent may have changed it. Compare the `.git` file with the original on your Mac and correct it, then run `block` |
| `MISSING` | If you removed the submodule on your Mac, run `block` again |
| `NOT BLOCKED`, anything else | Run `block` again |

#### Turn it off

```sh
pnpm hermes:sandbox:git:unblock modulo
```

This runs:

```sh
orb -m hermes-sandbox-modulo -u root sh -c '
  rm -f /etc/systemd/system/ssh.service.d/hermes-git-block.conf
  systemctl disable hermes-sandbox-git-block
  systemctl daemon-reload
  systemctl stop hermes-sandbox-git-block
  rm -f /etc/systemd/system/hermes-sandbox-git-block.service
  rm -f /usr/local/sbin/hermes-sandbox-git-block /etc/hermes-sandbox-git-block.conf
  rm -f /etc/hermes-sandbox-git-block.nested /etc/hermes-sandbox-git-block.empty
  systemctl daemon-reload
  systemctl start ssh
'
```

It also removes the hand-made `hide-jh-ai-git.service`. SSH stays up.

#### With other sandbox commands

- **`restart`, `mount` and `firewall`** restart the sandbox, and the block comes back with it. They stop before the restart if a blocked project has lost its own `.git` folder, because SSH would then stay off. For a submodule that is gone they only print a warning. Afterward they fail with a message if any `.git` is not covered, for example in a project you just added. See [Check it](#check-it).
- **`clone`** refuses while the project is mounted and the block is on. If you move to a clone later, the block skips it and SSH still starts. Run `unblock` to remove the leftover service.
- **Options** work as in the other sandbox commands. `-p dev --shared` uses the agent's sandbox, so it changes the block for everyone who shares it. `block` and `check` refuse a dedicated profile sandbox (`-p` alone) and `--no-mount`, because there is no project to cover.

#### If SSH does not start

If the block fails at startup, SSH stays off and the agent's commands fail. This is on purpose. The usual cause is a mounted project whose own `.git` folder is missing. A submodule that was removed on your Mac does not cause this: the block skips it with a warning in the log. Cron jobs and user services that the agent set up in the sandbox still run, and can reach `.git` if it exists.

These commands do not need SSH. Look at the error first:

```sh
orb -m hermes-sandbox-modulo -u root systemctl status hermes-sandbox-git-block
orb -m hermes-sandbox-modulo -u root journalctl -b -u hermes-sandbox-git-block
```

Then restore `.git` and run `pnpm hermes:sandbox:git:block modulo`, or remove the block with `pnpm hermes:sandbox:git:unblock modulo`. Both start SSH again. To do it by hand, open a root shell:

```sh
orb -m hermes-sandbox-modulo -u root
```

In that shell, run:

```sh
rm /etc/systemd/system/ssh.service.d/hermes-git-block.conf
systemctl daemon-reload
systemctl reset-failed ssh.service ssh.socket
systemctl start ssh
```

SSH then starts without the block, so finish with `block` or `unblock`.

### Restart a sandbox

```sh
pnpm hermes:sandbox:restart modulo
```

This runs:

```sh
orb restart hermes-sandbox-modulo
orb -m hermes-sandbox-modulo -u root systemctl is-active ssh.service
```

It waits until the sandbox and its SSH server are ready. This stops everything the agent is running there. A stopped sandbox is only started. With the [`.git` block](#block-git-in-mounted-projects) on, the script also checks it before and after. For a dedicated profile sandbox, pass `-p`. Add `--shared` if the profile uses the agent's sandbox.

### Move the old 3d-printing sandbox

Skip this unless you already have a `hermes-sandbox-3d-printing` VM made for the old `3d-printing` profile. The new `hermes-3d-printing` container uses the same sandbox name but has its own SSH key, so the VM does not accept it yet.

1. Check that `3d-printing` in `docker/hermes/docker-compose.yml` sets `HERMES_WRITE_SAFE_ROOT: /opt/data:/home/agent`, so the file tools can write in the sandbox.
2. Start the new container. If it is already running, this applies the setting. If `start` says its data directory is missing, set the agent up with [Docker](Docker.md) first.

    ```sh
    pnpm hermes:agent:start 3d-printing
    ```

3. Connect it to the existing VM:

    ```sh
    pnpm hermes:sandbox:key 3d-printing
    pnpm hermes:sandbox:user 3d-printing
    pnpm hermes:sandbox:test 3d-printing
    pnpm hermes:sandbox:switch 3d-printing
    pnpm hermes:sandbox:verify 3d-printing
    ```

`user` replaces the old key, so from then on the old profile's commands fail. Files in the VM stay. If `switch` says the firewall is missing, run `pnpm hermes:sandbox:firewall 3d-printing` and then `switch` again.

**Optional: retire the old profile.** Do this only after `verify` passes and you have moved anything you still need, such as its scheduled jobs. Deleting it permanently removes its config, keys, memories, sessions and skills, so back up the original install first:

```sh
pnpm hermes:backup hermes
pnpm hermes:agent:delete-profile 3d-printing
```

See [Full backup](Backup.md#full-backup) and [Deleting a profile](Docker.md#deleting-a-profile). This does not touch the new container or the VM.

### Profiles in the original container

This section uses an example profile called `research`. Do not give a profile the name of a service in `docker/hermes/docker-compose.yml`, such as `3d-printing`: their sandbox names would clash, so the script refuses.

A profile has its own terminal settings, so it needs its own sandbox even though it shares the `hermes` container. Sandboxing `hermes` does not sandbox its profiles.

#### Create a locked profile

A new profile is live as soon as it exists. It can also copy the SSH settings of `default`, so its commands may run in that agent's sandbox. Create it locked instead:

```sh
pnpm hermes:profile:create hermes -p research
```

This runs:

```sh
docker exec hermes sh -c '
  hermes profile create research --no-alias &&
  hermes -p research config set TERMINAL_SSH_HOST not-ready.invalid &&
  hermes -p research config set TERMINAL_SSH_USER agent &&
  hermes -p research config set terminal.backend ssh'
docker exec hermes hermes -p research config get terminal.backend
docker exec hermes hermes -p research config get TERMINAL_SSH_HOST
```

`not-ready.invalid` can never resolve, so terminal, file, and `execute_code` calls fail with an SSH error instead of running in the container. `pnpm hermes:sandbox:switch` in the [steps below](#sandbox-a-profile) replaces it with the real sandbox, which removes the lock. Do not use `pnpm hermes:sandbox:undo` on a locked profile: it sends its commands to the container.

Until `pnpm hermes:sandbox:verify` passes, do not give the profile Slack tokens, channel routes, scheduled jobs, or Kanban cards. The lock does not stop it from chatting, and `browser_exec`, plugins, and local MCP servers still run in the container.

#### Keep new profiles off Kanban

By default, the gateway starts any existing profile that has a card. To allow only the profiles you list, set this once on `default`:

```sh
docker exec hermes hermes config set kanban.dispatch_profiles "default,hermes-engineer"
docker exec hermes hermes kanban diagnostics
```

List every profile that takes cards. Cards for any other profile stay in `ready`. The second command prints the list in use.

After a new profile passes `pnpm hermes:sandbox:verify`, run `config set` again with its name added. The command replaces the whole list. To allow every profile again:

```sh
docker exec hermes hermes config unset kanban.dispatch_profiles
```

#### Sandbox a profile

Pass the parent agent and `-p` with the profile name:

```sh
pnpm hermes:sandbox:create hermes -p research
```

This runs:

```sh
orb config set machines.expose_ports_to_lan false
orb create --isolated ubuntu hermes-sandbox-research
docker exec -u hermes hermes ssh-keygen -R hermes-sandbox-research.orb.local
```

To set limits or packages, create `vms/hermes-sandbox-research.yml` first. See [VM files](#vm-files).

```sh
pnpm hermes:sandbox:key hermes -p research
```

This runs:

```sh
docker exec -u hermes hermes ssh-keygen -t ed25519 -N "" -f /opt/data/sandbox_key_research
docker exec -u hermes hermes cat /opt/data/sandbox_key_research.pub
```

```sh
pnpm hermes:sandbox:user hermes -p research
```

This runs:

```sh
docker exec -u hermes hermes cat /opt/data/sandbox_key_research.pub |
  orb -m hermes-sandbox-research -u root sh -c '
    apt-get update && apt-get install -y openssh-server
    echo "PasswordAuthentication no" > /etc/ssh/sshd_config.d/00-hermes.conf
    useradd -m -s /bin/bash agent
    mkdir -p /home/agent/.ssh
    cat > /home/agent/.ssh/authorized_keys
    chown -R agent:agent /home/agent/.ssh
    chmod 700 /home/agent /home/agent/.ssh
    chmod 600 /home/agent/.ssh/authorized_keys
    systemctl enable ssh
    systemctl restart ssh
  '
```

```sh
pnpm hermes:sandbox:test hermes -p research
```

This runs:

```sh
docker exec -u hermes hermes ssh -i /opt/data/sandbox_key_research \
  -o StrictHostKeyChecking=accept-new \
  agent@hermes-sandbox-research.orb.local 'hostname; whoami'
```

```sh
pnpm hermes:sandbox:switch hermes -p research
```

This runs:

```sh
docker exec hermes hermes -p research config set TERMINAL_SSH_HOST hermes-sandbox-research.orb.local
docker exec hermes hermes -p research config set TERMINAL_SSH_USER agent
docker exec hermes hermes -p research config set TERMINAL_SSH_KEY /opt/data/sandbox_key_research
docker exec hermes hermes -p research config set terminal.ssh_sync_files false
docker exec hermes hermes -p research config set terminal.ssh_passthrough_env false
docker exec hermes hermes -p research config set terminal.backend ssh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d hermes
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

```sh
pnpm hermes:sandbox:verify hermes -p research
```

This runs:

```sh
docker exec hermes hermes -p research doctor
docker exec hermes hermes -p research config get terminal.backend
docker exec hermes hermes -p research config get TERMINAL_SSH_HOST
docker exec hermes hermes -p research config get TERMINAL_SSH_USER
docker exec -u hermes hermes ssh -i /opt/data/sandbox_key_research \
  agent@hermes-sandbox-research.orb.local 'hostname; whoami'
docker exec -u hermes hermes ssh -i /opt/data/sandbox_key_research \
  agent@hermes-sandbox-research.orb.local 'ls /opt/data/.env'
```

The scripts use container `hermes`, sandbox `hermes-sandbox-research`, and key `/opt/data/sandbox_key_research`. A dedicated profile sandbox is created without a project mount. For a profile of any other agent, the sandbox name includes the agent: `modulo -p dev` uses `hermes-sandbox-modulo-dev`. Then ask the profile to run the same chat check as step 6.

If several profiles should share the parent agent's sandbox, create and switch the agent first, then switch each profile onto that same sandbox:

```sh
pnpm hermes:sandbox:switch modulo -p dev --shared
```

This runs:

```sh
docker exec hermes-modulo hermes -p dev config set TERMINAL_SSH_HOST hermes-sandbox-modulo.orb.local
docker exec hermes-modulo hermes -p dev config set TERMINAL_SSH_USER agent
docker exec hermes-modulo hermes -p dev config set TERMINAL_SSH_KEY /opt/data/sandbox_key
docker exec hermes-modulo hermes -p dev config set terminal.ssh_sync_files false
docker exec hermes-modulo hermes -p dev config set terminal.ssh_passthrough_env false
docker exec hermes-modulo hermes -p dev config set terminal.backend ssh
HERMES_UID="$(id -u)" HERMES_GID="$(id -g)" docker compose -f docker/hermes/docker-compose.yml up -d modulo
docker compose -f docker/hermes/docker-compose.yml restart modulo
```

The profile's keys, including its SSH key, still sit in the shared container, where a compromised plugin or MCP server in another profile could read them. For full separation, [move the profile to its own container](Docker.md).

### Undo the sandbox

```sh
pnpm hermes:sandbox:undo modulo
```

This runs:

```sh
docker exec hermes-modulo hermes config set terminal.backend local
docker compose -f docker/hermes/docker-compose.yml restart modulo
```

The agent's shell runs in its container again. Files it created in the sandbox stay there. For a dedicated profile sandbox, pass `-p`. Copy out what you need before deleting the sandbox:

```sh
pnpm hermes:sandbox:delete modulo
```

This runs:

```sh
orb delete hermes-sandbox-modulo
docker exec -u hermes hermes-modulo ssh-keygen -R hermes-sandbox-modulo.orb.local
```

The script asks you to type the sandbox name first. Pass `--force` to skip the prompt.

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

Docker installs do not use `hermes update`. Pull a new image and recreate the container. The data directory is kept. The new image migrates `config.yaml` and `.env` and writes timestamped backups first. Those stay in the same data directory, so [make a full backup](Backup.md#full-backup) before a big upgrade.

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
| `web_extract` fails with a DuckDuckGo search-only error | Run `pnpm hermes:web:extract:firecrawl`, then `pnpm hermes:restart`. |
| Sandbox SSH test cannot connect | Run `pnpm hermes:sandbox:test <name>`. Check that `orb list` shows the sandbox running. Try its IP address (`orb -m <sandbox> ip addr`) instead of `.orb.local`. If it times out, `isolate_network` may be on: run `pnpm hermes:sandbox:firewall <name>`, which turns it off and installs the firewall instead. |
| Sandbox name does not resolve | In OrbStack, check that **Settings → Network → Allow access to container domains & IPs** is on, then update OrbStack with `orb update`. This restarts all containers. |
| Sandbox cannot reach a service on your Mac or local network | The [sandbox firewall](#sandbox-firewall) blocks this on purpose. |
| Sandbox SSH test says `Permission denied (publickey)` | Run `pnpm hermes:sandbox:user <name>` again so `authorized_keys` holds the current public key. |
| Sandbox SSH reports `REMOTE HOST IDENTIFICATION HAS CHANGED` | Expected if you recreated the sandbox outside these scripts. Clear the saved key with `docker exec -u hermes <container> ssh-keygen -R <sandbox>.orb.local`, then run the test again. If you did not recreate it, find out why the key changed first. |
| Sandbox test says the project is not in the sandbox | Run `pnpm hermes:sandbox:mount <name>` or `pnpm hermes:sandbox:clone <name>`. Pass `--no-mount` if the sandbox has no project on purpose. |
| Sandbox user cannot write to a mounted project | Remove the mount and use a clone instead. See [Give the sandbox a project](#give-the-sandbox-a-project). |
| Sandbox SSH is refused or reset after a restart, and the [`.git` block](#block-git-in-mounted-projects) is on | The block may have failed, which keeps SSH off. Another restart does not help. See [If SSH does not start](#if-ssh-does-not-start). |
| Git does not work in a mounted project in the sandbox | Expected while the [`.git` block](#block-git-in-mounted-projects) is on. Use Git on your Mac, or run `pnpm hermes:sandbox:git:unblock <name>`. |
| `hermes:sandbox:git:check` says `NOT BLOCKED` or `MISSING` | A `.git` was added, changed or removed after you last ran `block`. If you did not do that yourself, an agent may have. See [Check it](#check-it) before you run `block` again. |
| `hermes:sandbox:git:block` says `Cannot block` | It found a `.git` that may be unsafe to cover, and changed nothing. See the table in [Block .git in mounted projects](#block-git-in-mounted-projects). |
| `Device or resource busy` when renaming or deleting a folder in the sandbox | The `.git` block pins the folders above each submodule. Do it on your Mac, then run `pnpm hermes:sandbox:git:block <name>` again. |
| The sandbox hangs or needs a restart | Run `pnpm hermes:sandbox:restart <name>`. |
| `Write denied` outside `HERMES_WRITE_SAFE_ROOT` after switching to a sandbox | Run `pnpm hermes:sandbox:switch <name>` so the Compose service includes `/home/agent`. For a project path, or if the service does not set the variable, add it yourself, for example `/opt/data:/home/agent`, and run `pnpm hermes:agent:start <name>`. |

For Slack problems, see [Slack Setup](Slack%20Setup.md#troubleshooting).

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
| `pnpm hermes:profile:create <name> -p <profile>` | Create a profile whose commands fail until it is switched to a sandbox |
| `pnpm hermes:sandbox:create <name>` | Create the agent's isolated OrbStack sandbox and its firewall |
| `pnpm hermes:sandbox:restart <name>` | Restart the sandbox, or start it if it is stopped, and wait until SSH is ready |
| `pnpm hermes:sandbox:firewall <name>` | Add or repair the firewall in an existing sandbox |
| `pnpm hermes:sandbox:key <name>` | Create or reuse the sandbox SSH key in the agent container |
| `pnpm hermes:sandbox:user <name>` | Install SSH and the `agent` user in the sandbox |
| `pnpm hermes:sandbox:test <name>` | Check SSH from the container to the sandbox |
| `pnpm hermes:sandbox:switch <name>` | Point the agent at the sandbox and recreate the container |
| `pnpm hermes:sandbox:verify <name>` | Run `hermes doctor`, confirm the agent is set to use the sandbox, and check that `/opt/data` is hidden |
| `pnpm hermes:sandbox:undo <name>` | Restore the local terminal backend |
| `pnpm hermes:sandbox:delete <name>` | Delete the agent's sandbox machine |
| `pnpm hermes:sandbox:mount <name>` | Mount the agent's Compose projects into an existing sandbox and restart it |
| `pnpm hermes:sandbox:clone <name>` | Create the agent's Compose project path in the sandbox for a Git clone |
| `pnpm hermes:sandbox:git:block <name>` | Stop the agent from opening any `.git` in its mounted projects, including submodules |
| `pnpm hermes:sandbox:git:check <name>` | Check that the `.git` block covers everything and that SSH waits for it |
| `pnpm hermes:sandbox:git:unblock <name>` | Remove the `.git` block |
| `pnpm vm:create <name>` | Create an ordinary OrbStack VM from `vms/<name>.yml` |
