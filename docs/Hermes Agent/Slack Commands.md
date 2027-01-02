# Slack Commands for Hermes

Commands you can type to the Hermes bot in Slack. The list below comes from Hermes's command registry (`hermes_cli/commands.py`). `/help` in Slack is the authoritative list for the version that is running.

## How to send a command

- **Direct message:** type `/command`, for example `/new`.
- **Channel or thread:** Slack blocks slash commands inside threads, so use `!` instead, for example `!new`.
- Commands are case-insensitive.

## Session

| Command | What it does |
| --- | --- |
| `/new` (`/reset`) `[name]` | Start a fresh session with empty context. The old transcript stays in history. |
| `/retry` | Resend your last message. |
| `/undo [N]` | Back up N of your turns and re-prompt. |
| `/title [name]` | Name the session. |
| `/compress` (`/compact`) | Compress the context. `here [N]` keeps the last N turns. `--preview` shows the result without applying it. |
| `/stop` | Stop the current run and kill its background processes. |
| `/rollback [N]` | List or restore filesystem checkpoints. |
| `/diff [mode] [--stat]` | Show Git changes in the working directory. |
| `/bg <prompt>` | Run a prompt in a separate background session. |
| `/btw <question>` | Ask a side question without interrupting the current work. |
| `/queue` (`/q`) `<prompt>` | Queue a prompt for the next turn. |
| `/steer <prompt>` | Add a message after the next tool call. |
| `/agents` (`/tasks`) | Show active agents and running tasks. |
| `/goal [text\|status\|pause\|resume\|clear]` | Set a standing goal across turns. |
| `/branch` (`/fork`) `[name]` | Branch the session. |
| `/resume [name]` | Resume a named session. |
| `/status` | Show session, model, token, and context info. |

## Configuration

| Command | What it does |
| --- | --- |
| `/model [name] [--global]` | Show or switch the model. Session-only unless `--global` is given. |
| `/personality [name]` | Set a personality. |
| `/reasoning [level\|show\|hide]` | Set reasoning effort or whether reasoning is shown. |
| `/fast [normal\|fast]` | Set the priority or fast processing tier. |
| `/voice [on\|off\|tts]` | Voice mode. |
| `/yolo` | Toggle approval bypass. Use with care. |
| `/busy [queue\|steer\|interrupt]` | Choose how new messages behave while Hermes is working. |
| `/footer [on\|off]` | Show or hide runtime metadata under replies. |

## Tools, skills, and scheduling

| Command | What it does |
| --- | --- |
| `/bundles` | List skill bundles. `/<name>` loads several skills. |
| `/learn <source>` | Learn a reusable skill from directories, URLs, or this chat. |
| `/memory [pending\|approve\|reject]` | Review pending memory writes. |
| `/suggestions` (`/suggest`) | Review suggested automations. |
| `/blueprint` (`/bp`) `[name]` | Set up an automation from a blueprint. |
| `/curator [sub]` | Skill maintenance: status, run, pin, archive. |
| `/kanban [sub]` | Multi-profile collaboration board. |
| `/moa <prompt>` | Send one prompt through the Mixture-of-Agents preset. |
| `/reload mcp` | Reload MCP servers. |
| `/reload skills` | Re-scan the skills directory. |

## Gateway

| Command | What it does |
| --- | --- |
| `/approve [session\|always]` | Approve a pending dangerous command. |
| `/deny [all] [reason]` | Deny a pending dangerous command. |
| `/restart` | Restart the gateway after active runs finish. |
| `/sethome` | Set the current chat as the home channel. |
| `/platforms [pause\|resume\|list]` | Show, pause, or resume platform connections. |

## Info

| Command | What it does |
| --- | --- |
| `/help [page]` | Show commands. |
| `/usage [reset]` | Show token usage and rate limits. |
| `/insights [days]` | Show usage analytics. |
| `/whoami` | Show your command access level. |
| `/profile` | Show the active profile. |
| `/update` | Update Hermes to the latest version. |
| `/version` (`/v`) | Show the version. |
| `/debug [upload\|local]` | Privacy notice and debug report. |

## Terminal-only commands

These are marked **(CLI)** in the registry and are not expected to work in Slack: `/clear`, `/config`, `/redraw`, `/prompt` (`/compose`), `/skin`, `/statusbar` (`/sb`), `/timestamps` (`/ts`), `/copy`, `/paste`, `/image`, `/journey` (`/learning`), `/handoff`, `/pet`, `/browser`, `/plugins`, `/tools`, `/toolsets`, `/skills`, `/cron`, `/verbose`, `/reload` (plain), `/quit` (`/exit`), `/backup`.

`/skills` and `/cron` are marked (CLI) in the registry, but check `/help` in Slack to see whether your version accepts them there.
