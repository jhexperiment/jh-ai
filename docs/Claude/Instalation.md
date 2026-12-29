# Install Claude Code

This guide installs the [Claude Code](https://code.claude.com/docs/en/overview) CLI on this Mac and gets a first session running. The native installer is the recommended path. It auto-updates in the background and places the `claude` command in `~/.local/bin`.

Official references:

- [Overview](https://code.claude.com/docs/en/overview)
- [Quickstart](https://code.claude.com/docs/en/quickstart)
- [Advanced setup](https://code.claude.com/docs/en/setup)
- [Authentication](https://code.claude.com/docs/en/authentication)
- [Troubleshoot installation and login](https://code.claude.com/docs/en/troubleshoot-install)
- [Development containers](https://code.claude.com/docs/en/devcontainer)
- [Choose a sandbox environment](https://code.claude.com/docs/en/sandbox-environments)
- [Enterprise network configuration](https://code.claude.com/docs/en/network-config)

## Prerequisites

- macOS 13.0 or later, with an x64 or Apple Silicon processor and at least 4 GB of RAM
- An internet connection
- Zsh, which is the default shell on this machine
- A paid Claude plan (Pro, Max, or Ultra), a Team or Enterprise seat, or a Claude Console account. The free claude.ai plan does not include Claude Code
- Git, if you want Claude Code to run Git commands. This Mac already has Git

Confirm the shell and Git:

```sh
echo $SHELL
sw_vers
git --version
```

## 1. Install with the native installer

Open Terminal and run:

```sh
curl -fsSL https://claude.ai/install.sh | bash
```

The installer downloads silently. When it finishes, close the terminal window and open a new one so the updated `PATH` is loaded.

This machine already includes `~/.local/bin` on `PATH`. If a later check still reports `command not found: claude`, add the directory for Zsh:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

The native installer puts the launcher at `~/.local/bin/claude` and the versioned binaries under `~/.local/share/claude/versions/`.

## Optional: install with Homebrew

Homebrew is already available on this Mac. Use this if you prefer to manage Claude Code with `brew`.

Stable channel, typically about a week behind and skips releases with major regressions:

```sh
brew install --cask claude-code
```

Latest channel, which receives new versions as soon as they ship:

```sh
brew install --cask claude-code@latest
```

Homebrew installs do not auto-update. Upgrade later with `brew upgrade claude-code` or `brew upgrade claude-code@latest`, depending on which cask you installed.

Keep one install method. If both the native installer and Homebrew are present, remove the extra copy so `claude` resolves to a single binary.

## 2. Verify the install

Open a new terminal window and run:

```sh
claude --version
claude doctor
```

A working install prints a version number followed by `(Claude Code)`. `claude doctor` reports install health, settings-file validation, and any warnings.

If the shell says `claude` is not found, confirm the binary exists and that its directory is on `PATH`:

```sh
ls -la ~/.local/bin/claude
echo $PATH | tr ':' '\n' | grep -Fx "$HOME/.local/bin"
```

## 3. Sign in

Start Claude Code from this repository, or any project directory:

```sh
cd ~/Projects/jh-ai
claude
```

On first launch, Claude Code opens a browser so you can sign in with the same claude.ai account that has your Pro, Max, Ultra, Team, or Enterprise plan. You can also sign in with a Claude Console account.

If the browser does not open, press `c` to copy the login URL. If the browser shows a login code instead of returning to the terminal, paste that code at the prompt. When login succeeds, the terminal prints `Login successful`.

You can also sign in before the first session:

```sh
claude auth login
claude auth status --text
```

To switch accounts or re-authenticate later, run `/login` inside a session. To sign out, run `/logout`.

If `ANTHROPIC_API_KEY` is set in your environment, Claude Code asks whether to use that key. Approving it bills API usage instead of your subscription. Unset the variable when you want the subscription login:

```sh
unset ANTHROPIC_API_KEY
```

Check which credential is active with `/status` inside a session.

## 4. Start using Claude Code

From a project directory:

```sh
claude
```

Useful shell commands:

| Command | What it does |
| --- | --- |
| `claude` | Start an interactive session |
| `claude "task"` | Start a session with an initial prompt |
| `claude -p "query"` | Run one query, then exit |
| `claude -c` | Continue the most recent conversation in this directory |
| `claude -r` | Resume a previous conversation |
| `claude update` | Apply an update immediately |
| `claude doctor` | Print install and settings diagnostics |

Inside a session, `/help` lists commands, `/clear` starts a new conversation, and `/exit` or Ctrl+D twice leaves Claude Code.

## Optional: VS Code or Cursor extension

The terminal CLI is independent of the editor extension. Install the CLI first if you want `claude` in Terminal.

1. Open the Extensions view (`Cmd+Shift+X`)
2. Search for **Claude Code**
3. Install the extension
4. Open the Command Palette (`Cmd+Shift+P`), type `Claude Code`, and choose **Open in New Tab**

The extension bundles its own copy of the CLI for the editor panel. It does not add `claude` to your `PATH`.

## Update

Native installs check for updates on startup and while running. The new version takes effect the next time you start Claude Code.

To update immediately:

```sh
claude update
```

Choose the release channel with `/config` → Auto-update channel, or in `~/.claude/settings.json`:

```json
{
  "autoUpdatesChannel": "stable"
}
```

`"latest"` is the default. `"stable"` is typically about one week old.

## Uninstall

Remove a native install:

```sh
rm -f ~/.local/bin/claude
rm -rf ~/.local/share/claude
```

Remove a Homebrew install of the cask you used:

```sh
brew uninstall --cask claude-code
```

or:

```sh
brew uninstall --cask claude-code@latest
```

Settings, session history, MCP config, and allowed tools live in `~/.claude` and `~/.claude.json`. Delete them only if you intend to wipe local Claude Code data. The VS Code extension, JetBrains plugin, and Desktop app also write to `~/.claude/`, so uninstall those first if they are still installed.

```sh
rm -rf ~/.claude
rm ~/.claude.json
```

From a project directory, project-local files are `.claude/` and `.mcp.json`.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| `zsh: command not found: claude` | Open a new terminal. Confirm `~/.local/bin/claude` exists and add `~/.local/bin` to `PATH` as shown in step 1. |
| Install script fails with `syntax error near unexpected token '<'` or `403` | The installer received HTML or was blocked. Check `curl -sI https://downloads.claude.ai/claude-code-releases/latest`. A working response starts with `HTTP/2 200`. |
| `Cask 'claude-code' is unavailable` | Run `brew update`, then install again. |
| Login prompt keeps appearing | Sign in again with `/login` or `claude auth login`. If `ANTHROPIC_API_KEY` is set, unset it and confirm the method with `/status`. |
| `Claude Code access has not been granted for this account` | Sign in with an account that has a paid plan, Team or Enterprise seat, or Console access. |
| `App unavailable in region` | Claude Code is limited to Anthropic supported countries. |
| Need the active login method | Run `/status` in a session, or `claude auth status --text` in the shell. |

If more than one `claude` is installed, keep a single copy:

```sh
which -a claude
```

## Other platforms

This machine is macOS. For other systems, the native commands are:

Windows PowerShell:

```powershell
irm https://claude.ai/install.ps1 | iex
```

Windows CMD:

```bat
curl -fsSL https://claude.ai/install.cmd -o install.cmd && install.cmd && del install.cmd
```

Linux and WSL use the same native command as macOS:

```sh
curl -fsSL https://claude.ai/install.sh | bash
```

Debian, Fedora, RHEL, Alpine, WinGet, and npm installs are covered in [Advanced setup](https://code.claude.com/docs/en/setup). npm is a fallback, not the recommended path.

## Optional: run Claude Code in Docker

A Docker container keeps Claude Code, its shell commands, and its tools inside one isolated environment. This repository mounts itself at `/workspace`, so edits Claude makes in the container show up in the local checkout.

Anthropic documents two Docker paths: a [dev container](https://code.claude.com/docs/en/devcontainer) for VS Code, Cursor, Codespaces, and other Dev Containers editors, and a [custom container](https://code.claude.com/docs/en/sandbox-environments) you build and run yourself. There is no maintained Anthropic CLI image to `docker pull`. This repo builds its own image from `docker/claude-code/Dockerfile` and starts it with `docker/claude-code/docker-compose.yml`. Hermes uses `docker/hermes/docker-compose.yml`.

Run these commands from the repository root. Each Docker step has a matching `pnpm` script.

This Mac already has Docker Compose. Confirm Docker is running:

```sh
pnpm claude:docker:check
```

This runs:

```sh
docker version
docker compose version
```

### Custom container for this repository

The image installs the native Claude Code CLI as the non-root `node` user and stores session state under `/home/node/.claude`.

```dockerfile
FROM node:22-bookworm

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
  && rm -rf /var/lib/apt/lists/* \
  && mkdir -p /home/node/.claude /home/node/.local \
  && chown -R node:node /home/node/.claude /home/node/.local

ENV PATH="/home/node/.local/bin:${PATH}"
ENV CLAUDE_CONFIG_DIR="/home/node/.claude"

USER node
RUN curl -fsSL https://claude.ai/install.sh | bash

WORKDIR /workspace
CMD ["claude"]
```

`docker/claude-code/docker-compose.yml` builds that image, bind-mounts the repository, and keeps login in the named volume `claude-code-config`:

```yaml
name: claude-code

services:
  claude-code:
    build:
      context: .
    image: jh-ai-claude-code:latest
    stdin_open: true
    tty: true
    working_dir: /workspace
    volumes:
      - ../..:/workspace
      - claude-code-config:/home/node/.claude
    environment:
      - CLAUDE_CONFIG_DIR=/home/node/.claude
      - ANTHROPIC_API_KEY
      - CLAUDE_CODE_OAUTH_TOKEN
    command: ["claude"]

volumes:
  claude-code-config:
    name: claude-code-config
```

Build the image:

```sh
pnpm claude:docker:build
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml build
```

Start an interactive session:

```sh
pnpm claude:docker:run
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm claude-code
```

Compose creates `claude-code-config` on first run. Use a TTY so the terminal stays interactive. The container exits when you leave Claude Code.

Confirm the CLI is on the image:

```sh
pnpm claude:docker:version
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm --no-TTY claude-code claude --version
```

Open a shell in the same container when you need to inspect the install:

```sh
pnpm claude:docker:shell
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm --entrypoint bash claude-code
```

A one-shot query looks like this:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm --no-TTY \
  claude-code claude -p "what does this project do?"
```

### Sign in inside the container

On first launch, Claude Code prints a login URL. The browser on this Mac often cannot reach the callback listener inside the container, so finish sign-in with the paste-code flow:

1. Press `c` to copy the login URL, or copy the URL printed above the paste prompt
2. Open that URL in a browser on this Mac and sign in
3. Paste the code the browser shows into the terminal at `Paste code here`

If pasting into the interactive prompt does nothing, run:

```sh
pnpm claude:docker:login
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm claude-code claude auth login
```

That command reads the code from stdin.

For unattended or repeated container runs, generate a long-lived subscription token on the host:

```sh
claude setup-token
```

Then export `CLAUDE_CODE_OAUTH_TOKEN` in the host shell and start the container again. Compose forwards that variable when it is set. A Console API key can be passed the same way as `ANTHROPIC_API_KEY`. That key bills API usage instead of the subscription.

Do not copy the host `~/.claude` directory into the container, and do not mount host secrets such as `~/.ssh` or cloud credential files. Prefer repository-scoped or short-lived tokens.

### What the mount can reach

The bind-mounted project is writable from the container and from this Mac. A session can change any file in that checkout. Keep the rest of the host outside the container: extra volume mounts and `--privileged` expand what Claude can read or change.

The container needs outbound HTTPS. At minimum, allow:

- `api.anthropic.com` for model requests
- `claude.ai`, `claude.com`, and `platform.claude.com` for sign-in and token refresh
- `downloads.claude.ai` for the native installer and updates
- `registry.npmjs.org` when plugins or `npx` MCP servers are used

The full allowlist is in [Enterprise network configuration](https://code.claude.com/docs/en/network-config).

`--dangerously-skip-permissions` is for unattended runs inside a container, VM, or sandbox runtime, and only as a non-root user. Claude Code refuses that flag when it starts as root. Skipping prompts still lets Claude edit the bind-mounted workspace.

Rebuild the image when you want a newer Claude Code version baked in:

```sh
pnpm claude:docker:build
```

Native installs can also update inside a running container volume if `downloads.claude.ai` is reachable:

```sh
pnpm claude:docker:update
```

This runs:

```sh
docker compose -f docker/claude-code/docker-compose.yml run --rm --no-TTY claude-code claude update
```

A container update does not rewrite the image. The next rebuild is what refreshes the baked-in binary.

### pnpm script reference

| Script | Docker command |
| --- | --- |
| `pnpm claude:docker:check` | `docker version` and `docker compose version` |
| `pnpm claude:docker:build` | `docker compose -f docker/claude-code/docker-compose.yml build` |
| `pnpm claude:docker:run` | Interactive Claude Code session |
| `pnpm claude:docker:shell` | Bash shell in the Claude Code container |
| `pnpm claude:docker:version` | `claude --version` in the container |
| `pnpm claude:docker:login` | `claude auth login` in the container |
| `pnpm claude:docker:update` | `claude update` in the container |

### Dev container in VS Code or Cursor

Use this when you want the editor, terminal, and Claude Code to share one container.

Create `.devcontainer/devcontainer.json`:

```json
{
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu",
  "features": {
    "ghcr.io/anthropics/devcontainer-features/claude-code:1.0": {}
  },
  "mounts": [
    "source=claude-code-config,target=/home/vscode/.claude,type=volume"
  ],
  "containerEnv": {
    "CLAUDE_CONFIG_DIR": "/home/vscode/.claude"
  }
}
```

The `:1.0` tag pins the feature install script. The feature installs the latest Claude Code CLI. If the build stops with `Failed to install Node.js and npm`, add `"ghcr.io/devcontainers/features/node:1": {}` above the Claude Code feature and rebuild.

In the editor, run **Dev Containers: Rebuild Container**, open a terminal in the container, and run `claude`. Replace `/home/vscode` if the container user has a different home directory. `CLAUDE_CONFIG_DIR` must point at the volume, or `~/.claude.json` is discarded on rebuild and first-launch setup repeats.

The [reference container](https://github.com/anthropics/claude-code/tree/main/.devcontainer) in the Claude Code repository adds a default-deny firewall and persistent volumes. Copy that `.devcontainer/` directory into a project and adjust the Dockerfile for the project's toolchain.

### Docker troubleshooting

| Problem | What to do |
| --- | --- |
| Browser signs in, then `localhost` fails | Copy the login URL from the container terminal, finish sign-in in a Mac browser, and paste the code back. |
| First-launch setup repeats after rebuild | Mount a volume at the container user's `~/.claude` and set `CLAUDE_CONFIG_DIR` to that same path. |
| `claude: command not found` in the container | Rebuild the image and confirm `PATH` includes `/home/node/.local/bin`. |
| `Unable to connect to Anthropic services` | The container needs outbound HTTPS to `api.anthropic.com` and `platform.claude.com`. |
| Permission errors writing the project | Run as the image's non-root user. On Docker Desktop, keep the project bind-mounted at `/workspace`. |
| Need a newer CLI | Rebuild the image, or run `claude update` inside a container that can reach `downloads.claude.ai`. |
