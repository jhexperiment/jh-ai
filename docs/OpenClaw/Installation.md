# Install OpenClaw

This guide installs [OpenClaw](https://docs.openclaw.ai/) on this Mac and gets a first chat running. OpenClaw is a self-hosted Gateway that connects chat apps, the Control UI, and the CLI to an AI agent. The recommended path is the official installer. It installs a supported Node.js runtime when needed, installs the `openclaw` CLI, and starts onboarding.

On this Mac, nvm currently defaults to Node `v18.18.2`. OpenClaw needs Node 24.16.0+ or 26.1.0+, so switch Node before a manual npm install. The installer can provision Node itself.

Official references:

- [Overview](https://docs.openclaw.ai/)
- [Getting started](https://docs.openclaw.ai/start/getting-started)
- [Install](https://docs.openclaw.ai/install)
- [Installer scripts](https://docs.openclaw.ai/install/installer)
- [Node.js](https://docs.openclaw.ai/install/node)
- [Onboarding](https://docs.openclaw.ai/start/onboarding)
- [macOS app](https://docs.openclaw.ai/platforms/macos)
- [Chat channels](https://docs.openclaw.ai/channels)
- [Slack setup](https://docs.openclaw.ai/channels/slack/setup)
- [Docker](https://docs.openclaw.ai/install/docker)
- [Docker Compose operations](https://docs.openclaw.ai/install/docker/compose-operations)
- [Docker networking and storage](https://docs.openclaw.ai/install/docker/networking-and-storage)
- [Docker environment variables](https://docs.openclaw.ai/install/docker/environment-variables)
- [Docker troubleshooting](https://docs.openclaw.ai/install/docker/sandbox-and-troubleshooting)
- [Updating](https://docs.openclaw.ai/install/updating)
- [Backups](https://docs.openclaw.ai/install/backups)
- [Uninstall](https://docs.openclaw.ai/install/uninstall)

## Prerequisites

- macOS 13.5 or later for the CLI and Gateway. This Mac is on macOS 26.6, Apple Silicon
- Node.js 24.16.0+ on 24.x, or 26.1.0+. Node 26 is recommended. For the December 2026 security fixes, use 24.24.0+ or 26.15.1+
- An internet connection
- Zsh, which is the default shell on this machine
- Git. This Mac already has Git
- A chat model: a provider sign-in, an API key, a Claude Code or Codex CLI login, or a local model in Llama, llama.cpp, LM Studio, or Ollama
- About 500 MB of free disk for the CLI, plus space for sessions and the workspace

Confirm the shell, OS, Git, and Node:

```sh
echo $SHELL
sw_vers
uname -m
git --version
node -v
nvm current
```

This Mac already has nvm. Supported versions already installed include `v24.20.0`. That build can run OpenClaw, and it sits below the recommended 24.24.0 security floor. Node 18 and Node 22 cannot run the current OpenClaw release.

## 1. Switch to a supported Node.js

Open Terminal and run:

```sh
nvm install 26
nvm alias default 26
nvm use 26
node -v
npm -v
```

`nvm install 26` installs the current Node 26 release. The latest 26.x build available to nvm right now is `v26.15.1`, which meets the recommended floor. After the install, `node -v` should print `v26.15.1` or newer.

Keep nvm as the Node source on this machine. New terminals load nvm first, then Homebrew, then `/usr/local/bin/node` (currently `v20.12.0`).

If you skip this step and run the installer, it reuses a compatible nvm version when one exists and prints `nvm use <version>`. Your nvm default stays unchanged unless you change it.

## 2. Install with the installer script

```sh
curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install.sh | bash
```

The installer detects macOS, installs Git if needed, installs the global npm package, and starts onboarding. Running the same installer later updates OpenClaw, keeps your config, refreshes the Gateway service, and runs `openclaw doctor --fix`.

To install the CLI and skip onboarding:

```sh
curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install.sh | bash -s -- --no-onboard
```

When the installer finishes, close the terminal window and open a new one so the updated `PATH` and nvm default are loaded.

If a later check reports `command not found: openclaw`, find npm's global bin directory and add it to Zsh:

```sh
npm prefix -g
echo 'export PATH="$(npm prefix -g)/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

With nvm, that prefix is the active Node version directory, for example `~/.nvm/versions/node/v26.15.1`.

## Optional: install with npm

Use this if Node 26 is already active and you prefer to manage the package yourself:

```sh
node -v
npm install -g openclaw@latest --allow-scripts=openclaw
openclaw onboard --install-daemon
```

Check `npm -v` after switching Node. npm 12 and npm 11.16+ need `--allow-scripts=openclaw`. On npm 11.15 and earlier, omit that flag. If npm says install scripts are blocked because they are outside `allowScripts`, run the same install again with the flag.

If pnpm is available for the active Node version, the matching global install is:

```sh
pnpm add -g --allow-build=openclaw openclaw@latest
openclaw onboard --install-daemon
```

`--allow-build=openclaw` is required. After `nvm use 26`, install pnpm for that Node if `pnpm` is missing. If pnpm reports that its global bin directory is missing from `PATH`, run `pnpm setup`, open a new terminal, and retry.

Keep one install method. If the installer, npm, pnpm, a Git checkout, and the macOS app are all present, keep a single `openclaw` on `PATH`.

## Optional: macOS menu bar app

This Mac meets the current app requirement of macOS 26.2. The app is a menu bar companion: status, permissions, chat, voice, and node mode. Download the Apple Silicon DMG from [OpenClaw GitHub releases](https://github.com/openclaw/openclaw/releases):

- `OpenClaw-<version>-arm64.dmg` for this Mac
- `OpenClaw-<version>.dmg` is the universal build

Install `OpenClaw.app`, then launch it. On a fresh install the app starts a local Gateway and opens onboarding in the dashboard.

The CLI install above is enough to run the Gateway. Add the app when you want menu bar status, macOS permissions, and this Mac as a paired node. Keep the app and the CLI on compatible versions. The app updater can update both when the app owns the local Gateway.

## Optional: local prefix installer

Use this to keep Node and OpenClaw under one prefix, `~/.openclaw` by default:

```sh
curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install-cli.sh | bash
```

If `~/.openclaw/bin` is missing from `PATH`, add it for Zsh:

```sh
echo 'export PATH="$HOME/.openclaw/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

This prefix installer skips onboarding by default. Run `openclaw onboard` afterward.

## 3. Verify the install

Open a new terminal window and run:

```sh
openclaw --version
openclaw doctor
openclaw gateway status
```

A working CLI prints a version number. After onboarding, `openclaw gateway status` should show the Gateway listening on port `18789`. `openclaw doctor` reports config and state issues, and can offer repairs.

If the shell says `openclaw` is not found:

```sh
node -v
npm prefix -g
echo "$PATH" | tr ':' '\n' | head
which -a openclaw
```

## 4. Run onboarding

The installer starts this automatically. You can also run it yourself:

```sh
openclaw onboard
```

On a fresh install, choose **Quick start**. It finds AI access already on this Mac, tests the connection you pick with a real reply, asks whether to keep OpenClaw running in the background, and opens the dashboard. **Custom setup** walks through telemetry, agent name, access mode, and optional steps. `openclaw onboard --classic` is the older step-by-step wizard.

Quick start can reuse:

- saved OpenClaw auth profiles
- a Codex or Claude Code login already on this Mac
- `OPENAI_API_KEY` or `ANTHROPIC_API_KEY`
- a local model already loaded in Ollama, LM Studio, Llama, or llama.cpp

You can skip memory embeddings. Run `openclaw onboard` again later to change the model. Use `openclaw configure` for other settings.

If you declined background mode, stop the foreground Gateway with Ctrl+C, then install the LaunchAgent:

```sh
openclaw gateway install
openclaw gateway start
```

`openclaw gateway start` waits until the Gateway is ready. It leaves a Gateway that is already running as-is.

## 5. Open the dashboard and send a message

```sh
openclaw dashboard
```

The local Control UI is `http://127.0.0.1:18789/`. Send a short message in the chat. A reply confirms that the model, Gateway, and UI are working.

If the dashboard asks for a Gateway secret, run this in a terminal on this Mac and paste the token:

```sh
openclaw gateway auth-token --show
```

`openclaw` with no arguments opens the terminal UI. Reopen the web UI later with `openclaw dashboard`.

Useful shell commands:

| Command | What it does |
| --- | --- |
| `openclaw` | Start the terminal UI |
| `openclaw onboard` | Connect a model and finish first-run setup |
| `openclaw dashboard` | Open the Control UI |
| `openclaw gateway status` | Show whether the Gateway is running |
| `openclaw gateway start` | Start the background Gateway |
| `openclaw gateway stop` | Stop the background Gateway |
| `openclaw gateway restart` | Restart the Gateway |
| `openclaw doctor` | Check and repair config and state |
| `openclaw models status` | Show provider auth and model availability |
| `openclaw logs --follow` | Follow the live log |
| `openclaw update` | Update the CLI and Gateway |

Config and state live in `~/.openclaw`. The default agent workspace is `~/.openclaw/workspace`. The main config file is `~/.openclaw/openclaw.json`.

## Optional: connect Telegram

Telegram is the fastest chat channel. Create a bot with [@BotFather](https://t.me/BotFather) (`/newbot`) and copy the token, then run:

```sh
openclaw channels add --channel telegram
```

Paste the token when asked. Setup can connect your Telegram account so only you can DM the bot. Then check the channel:

```sh
openclaw channels status --probe
```

If you skipped account connect, message the bot and approve the pairing code:

```sh
openclaw pairing list telegram
openclaw pairing approve telegram <CODE>
```

Slack, Discord, WhatsApp, and the other channels are listed in [Chat channels](https://docs.openclaw.ai/channels). Slack needs the official plugin, then a Slack app, bot token, and app-level token. Follow [Slack setup](https://docs.openclaw.ai/channels/slack/setup):

```sh
openclaw plugins install @openclaw/slack
```

## Update

For the npm, pnpm, or installer CLI:

```sh
openclaw update
openclaw update status
```

Preview first with `openclaw update --dry-run`. Choose a channel with `openclaw update --channel beta`, `--channel extended-stable`, or `--channel dev`.

The macOS app updates from Dashboard → Settings → Updates → This Mac. A Docker install updates by pulling a new image and recreating the container.

After you change Node with nvm, run `openclaw update` or `openclaw gateway restart` so the LaunchAgent uses the new runtime.

## Uninstall

Preview what a full removal would delete:

```sh
openclaw uninstall --dry-run --all
```

Remove the Gateway service, state, workspace, and macOS app:

```sh
openclaw doctor --fix
openclaw uninstall --all
```

`openclaw uninstall` with no flags preselects only the Gateway service. On macOS, delete the leftover log if you do not need it:

```sh
rm -f ~/Library/Logs/openclaw/gateway.log
```

Then remove the CLI that owns this install. For the default npm install, use the same nvm Node that installed it:

```sh
nvm use 26
npm rm -g openclaw
```

If you installed the macOS app:

```sh
rm -rf /Applications/OpenClaw.app
```

Settings, sessions, credentials, and the workspace live under `~/.openclaw`. Delete that directory only when you intend to wipe local OpenClaw data, and only after moving any workspace files you want to keep.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| `zsh: command not found: openclaw` | Open a new terminal. Confirm `npm prefix -g` and add `<prefix>/bin` to `PATH`. |
| `Running on an unsupported Node` | Run `nvm use 26` and `nvm alias default 26`. The CLI can also offer a private Node under `~/.openclaw/tools/cli-node`. |
| Node 24.20.0 starts with a security warning | Upgrade to Node 24.24.0+ or 26.15.1+, then restart the Gateway. |
| Installer or `npx` fails after a Node upgrade | Use npm 11.2 or newer and run the `npm cache npx rm` command printed in the error, then retry. |
| Dashboard asks for a token | Run `openclaw gateway auth-token --show` and paste the value into Gateway secret. |
| Chat times out or stays at 0 tokens | Run `openclaw gateway restart`, `openclaw models status`, and `openclaw logs --follow`. |
| Gateway service installed but dashboard is down | Run `openclaw gateway status --deep`. |
| Need a sanitized first-run report | Run `openclaw triage --non-interactive`. |

If more than one `openclaw` is installed, keep a single copy:

```sh
which -a openclaw
```

## Other platforms

This machine is macOS. For other systems:

Windows PowerShell:

```powershell
iwr -useb https://openclaw.ai/install.ps1 | iex
```

Linux and WSL2 use the same installer as macOS:

```sh
curl -fsSL https://openclaw.ai/install.sh | bash
```

Windows desktop users can start with the Windows Hub app. Linux, VPS, Nix, and from-source installs are covered on the [Install](https://docs.openclaw.ai/install) page.

## Optional: run OpenClaw in Docker

A container keeps the Gateway, Node runtime, and OpenClaw process off the host. Use this when you want an isolated always-on Gateway. The CLI install above is still the simpler path for day-to-day use on this Mac.

Docker here is OrbStack. Compose is already available. A published image uses the Node runtime inside the container. Building from source needs at least 6 GB of RAM; this Mac has about 16 GB.

Official images are `ghcr.io/openclaw/openclaw` and the Docker Hub mirror `openclaw/openclaw`. Use those two registries only.

| Tag | Follows |
| --- | --- |
| `latest`, `main` | Stable releases |
| `extended-stable` | Extended-stable releases |
| `2026.12.22` | One pinned release |
| `latest-browser` | Stable release plus Chromium for the Control UI browser |
| `slim` | Smaller image without optional extras |

The default images already bundle the `codex` and `diagnostics-otel` plugins. Pin a version tag when you want a fixed release. `latest` is rebuilt weekly with current OS security updates.

Run the Docker commands below from the repository root. `pnpm openclaw:setup` is the setup entry point.

Run only one Gateway against a state directory. If you also install the host CLI later, stop the other Gateway first. A host CLI install defaults to `~/.openclaw`. This repo's Docker setup stores state in `~/Projects/AI/.openclaw`.

### 1. Confirm Docker

```sh
docker version
docker compose version
```

This Mac currently reports Docker Engine for OrbStack and Compose `v5.5.0`. Port `18789` should be free before the first start:

```sh
lsof -nP -iTCP:18789 -sTCP:LISTEN
```

### 2. Use the Docker files in this repo

The Gateway image is published. Compose, `setup.sh`, and the helper scripts live in `docker/openclaw`. The OpenClaw source submodule at `packages/openclaw` is only needed when you build `openclaw:local`.

From the repository root:

```sh
cd ~/Projects/jh-ai
pnpm openclaw:paths
```

`pnpm openclaw:paths` prints the Compose directory and the host paths setup will use. The defaults keep OpenClaw data next to Hermes:

| Variable | Default |
| --- | --- |
| Compose files | `docker/openclaw` |
| `OPENCLAW_CONFIG_DIR` | `~/Projects/AI/.openclaw` |
| `OPENCLAW_WORKSPACE_DIR` | `~/Projects/AI/.openclaw/workspace` |
| `OPENCLAW_AUTH_PROFILE_SECRET_DIR` | `~/Projects/AI/.openclaw-auth-profile-secrets` |
| `OPENCLAW_ENV_FILE` | `~/Projects/AI/openclaw/.env` |
| `OPENCLAW_IMAGE` | `ghcr.io/openclaw/openclaw:latest` |
| `OPENCLAW_TZ` | `Pacific/Honolulu` |

Override any of those in the environment before setup:

```sh
OPENCLAW_CONFIG_DIR="$HOME/Projects/AI/.openclaw" pnpm openclaw:paths
OPENCLAW_ENV_FILE="$HOME/Projects/AI/openclaw/.env" pnpm openclaw:paths
```

`setup.sh` writes the env file to `~/Projects/AI/openclaw/.env`. If you enable extra mounts, a home volume, or sandboxing, it writes `docker-compose.extra.yml` and `docker-compose.sandbox.yml` in `docker/openclaw`. Those generated files are gitignored. Later Compose commands go through `pnpm openclaw:compose`, which loads the env file and includes the extra Compose files when they exist.

### 3. Start with the published image

```sh
pnpm openclaw:setup
```

This runs `scripts/openclaw.sh setup`, which sets the path, image, timezone, and env-file defaults above, then executes `docker/openclaw/scripts/docker/setup.sh`.

`setup.sh` pulls the image, creates the host directories, writes `~/Projects/AI/openclaw/.env`, generates a Gateway token, runs interactive onboarding, and starts the Gateway. Onboarding in Docker pins local mode, token auth, and bind `lan` so the published host port works. It skips installing a LaunchAgent because Compose manages the process. Setup also prints Compose commands from `docker/openclaw`. Run later Compose commands with `pnpm openclaw:compose` so they keep reading that env file.

To use the Control UI browser, start with the browser image instead:

```sh
OPENCLAW_IMAGE="ghcr.io/openclaw/openclaw:latest-browser" pnpm openclaw:setup
```

To build the image locally, initialize the source submodule first. That tags the result `openclaw:local`:

```sh
git submodule update --init packages/openclaw
OPENCLAW_IMAGE="openclaw:local" pnpm openclaw:setup
```

Pass extra `setup.sh` flags after `--`:

```sh
pnpm openclaw:setup -- --offline
```

To change the image or timezone later, edit `~/Projects/AI/openclaw/.env` and recreate the Gateway as shown in [Upgrade](#upgrade-the-docker-install). Rerunning `pnpm openclaw:setup` rewrites the env file from the current shell and the script defaults, so export the same path variables again if you changed them.

### 4. Finish onboarding

The wizard asks for a model provider. Sign in, paste an API key, or reuse a detected login. If you pick OpenAI Codex OAuth, copy the full redirect URL from the browser and paste it back into the wizard.

Inside the container, `127.0.0.1` is the container itself. Host LM Studio and Ollama use `host.docker.internal`:

| Provider | Host URL | Docker URL |
| --- | --- | --- |
| LM Studio | `http://127.0.0.1:1234` | `http://host.docker.internal:1234` |
| Ollama | `http://127.0.0.1:11434` | `http://host.docker.internal:11434` |

Those host services must listen on an address Docker can reach:

```sh
lms server start --port 1234 --bind 0.0.0.0
OLLAMA_HOST=0.0.0.0:11434 ollama serve
```

When setup finishes, it prints the config path, workspace path, and log commands. The token stays in `~/Projects/AI/openclaw/.env` and in `openclaw.json`.

### 5. Open the Control UI

Open `http://127.0.0.1:18789/` and paste `OPENCLAW_GATEWAY_TOKEN` from `~/Projects/AI/openclaw/.env` into Settings. `config get` hides that token.

Need the dashboard URL again, from the repository root:

```sh
cd ~/Projects/jh-ai
pnpm openclaw:compose -- run --rm openclaw-cli dashboard --no-open
```

If the Control UI asks to pair this browser:

```sh
pnpm openclaw:compose -- run --rm openclaw-cli devices list
pnpm openclaw:compose -- run --rm openclaw-cli devices approve <requestId>
```

Send a short chat message. A reply confirms the container Gateway, model, and UI.

Check health from the host:

```sh
curl -fsS http://127.0.0.1:18789/healthz
curl -fsS http://127.0.0.1:18789/readyz
pnpm openclaw:compose -- ps
pnpm openclaw:compose -- logs -f openclaw-gateway
```

`openclaw-cli` works after the Gateway container is running. It shares the Gateway network and process namespace.

### What persists

Compose bind-mounts three host directories. They survive container replacement:

| Host path | Container path | Contents |
| --- | --- | --- |
| `~/Projects/AI/.openclaw` | `/home/node/.openclaw` | `openclaw.json`, secrets, databases, sign-ins, plugins |
| `~/Projects/AI/.openclaw/workspace` | `/home/node/.openclaw/workspace` | Agent workspace |
| `~/Projects/AI/.openclaw-auth-profile-secrets` | `/home/node/.config/openclaw` | Recovery key for older encrypted OAuth credentials |

The Compose env file lives at `~/Projects/AI/openclaw/.env`. It holds the Gateway token, image, timezone, and host paths Compose uses for those mounts.

Keep those directories and the env file on this Mac's local disk. Treat `~/Projects/AI/.openclaw`, `~/Projects/AI/openclaw/.env`, and their backups as credentials.

To persist `/home/node` as well, for a later Claude Code install inside the container:

```sh
OPENCLAW_HOME_VOLUME="openclaw_home" pnpm openclaw:setup
```

Install Claude Code in the container after the home volume exists. See [Claude CLI backend in Docker](https://docs.openclaw.ai/install/docker/networking-and-storage). `pnpm openclaw:compose` includes `docker-compose.extra.yml` automatically when that file exists.

### Day-to-day commands

Run these from the repository root:

| Task | Command |
| --- | --- |
| Start | `pnpm openclaw:compose -- up -d openclaw-gateway` |
| Stop | `pnpm openclaw:compose -- down` |
| Restart | `pnpm openclaw:compose -- restart openclaw-gateway` |
| Status | `pnpm openclaw:compose -- ps` |
| Logs | `pnpm openclaw:compose -- logs -f openclaw-gateway` |
| Gateway shell | `pnpm openclaw:compose -- exec openclaw-gateway bash` |
| Terminal UI | `pnpm openclaw:compose -- exec openclaw-gateway openclaw tui` |
| CLI | `pnpm openclaw:compose -- run --rm openclaw-cli <command>` |
| Doctor | `pnpm openclaw:compose -- run --rm openclaw-cli doctor --json` |
| Model status | `pnpm openclaw:compose -- run --rm openclaw-cli models status` |

After a crash, a new Gateway container can wait up to 90 seconds before it takes over. After changing `~/Projects/AI/openclaw/.env`, recreate the Gateway with `pnpm openclaw:compose -- up -d openclaw-gateway`. `docker compose restart` keeps the old environment.

The Gateway can need several minutes to save state and stop. For a custom Compose override, give `openclaw-gateway` `stop_grace_period: 340s`.

### Connect a channel from Docker

Telegram:

```sh
pnpm openclaw:compose -- run --rm openclaw-cli channels add --channel telegram --token "<token>"
pnpm openclaw:compose -- run --rm openclaw-cli channels status --probe
```

WhatsApp QR login:

```sh
pnpm openclaw:compose -- run --rm openclaw-cli channels login --channel whatsapp
```

Discord:

```sh
pnpm openclaw:compose -- run --rm openclaw-cli channels add --channel discord --token "<token>"
```

Slack still needs the plugin and the Slack app from [Slack setup](https://docs.openclaw.ai/channels/slack/setup):

```sh
pnpm openclaw:compose -- run --rm openclaw-cli plugins install @openclaw/slack
```

### Upgrade the Docker install

Upgrade a container install by pulling a new image and recreating the Gateway. Back up first.

From the repository root, with the Gateway running:

```sh
mkdir -p ~/Backups/openclaw
pnpm openclaw:compose -- run --rm \
  -v "$HOME/Backups/openclaw:/backup" \
  openclaw-cli backup create --output /backup --verify
```

Then pull the new image and replace the container:

```sh
pnpm openclaw:compose -- pull openclaw-gateway openclaw-cli
pnpm openclaw:compose -- stop openclaw-gateway
pnpm openclaw:compose -- up -d openclaw-gateway
pnpm openclaw:compose -- run --rm openclaw-cli doctor --json
```

A newer Gateway migrates state when it starts. Keep the backup and the previous image until the new Gateway is healthy. If the Gateway exits with code `78`, stop it and run Doctor against the same mounts:

```sh
docker run --rm -v "$HOME/Projects/AI/.openclaw:/home/node/.openclaw" \
  ghcr.io/openclaw/openclaw:latest openclaw doctor --fix
```

To switch an existing install to the browser image, set `OPENCLAW_IMAGE=ghcr.io/openclaw/openclaw:latest-browser` in `~/Projects/AI/openclaw/.env`, then pull and recreate.

### Remove the Docker install

Stop the stack from the repository root:

```sh
cd ~/Projects/jh-ai
pnpm openclaw:compose -- down
```

If you created a home volume, list it and remove it only when you intend to wipe `/home/node`. Compose prefixes the volume with the project name:

```sh
docker volume ls | grep openclaw_home
docker volume rm <volume-name>
```

Remove the image you pulled:

```sh
docker rmi ghcr.io/openclaw/openclaw:latest
```

State, credentials, and the workspace stay in `~/Projects/AI/.openclaw` and `~/Projects/AI/.openclaw-auth-profile-secrets`. The Compose env file stays in `~/Projects/AI/openclaw/.env`. Delete those paths only when you intend to wipe local OpenClaw data, and only after moving any workspace files you want to keep. Leave `docker/openclaw` in place. It is the Compose project for this repo.

### Docker troubleshooting

| Problem | What to do |
| --- | --- |
| Control UI asks for a token | Paste `OPENCLAW_GATEWAY_TOKEN` from `~/Projects/AI/openclaw/.env`. |
| Control UI asks to pair the browser | Run `devices list`, then `devices approve <requestId>`. |
| Dashboard URL shows `ws://172.x.x.x` | Reset bind with the `config set` command in [Docker troubleshooting](https://docs.openclaw.ai/install/docker/sandbox-and-troubleshooting). |
| `openclaw-cli` fails with `EAI_AGAIN` | Retry the plugin or network command with the temporary Compose override from [Compose operations](https://docs.openclaw.ai/install/docker/compose-operations). |
| Permission error on state | The image runs as UID 1000. Confirm the three host directories exist and are writable. |
| Local model times out | Point the provider at `host.docker.internal`, and bind LM Studio or Ollama to `0.0.0.0`. |
| Source build exits 137 | Give Docker at least 6 GB of RAM, or use the published image. |
| Gateway keeps restarting or exits `78` | Stop the container, then run `openclaw doctor --fix` with the same state mount. |
| Need a newer release | Pull the image and recreate the Gateway. |
| Local build cannot find the Dockerfile | Run `git submodule update --init packages/openclaw` from the repository root. |

Agent sandboxing is separate from running the Gateway in Docker. Leave it off unless you want tool commands in extra containers. Enable it with `OPENCLAW_SANDBOX=1 pnpm openclaw:setup`. Full sandbox, Podman, and VPS notes are in the [Docker](https://docs.openclaw.ai/install/docker) guide.
