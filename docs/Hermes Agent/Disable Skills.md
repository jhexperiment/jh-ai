# Turn Off Skills an Agent Does Not Need

Disable a skill to hide it from an agent without deleting it. You can turn it back on at any time.

Run the commands on your Mac from the repository root. The agent's container must be running. Pass `hermes` for the original install or an isolated agent's name, such as `modulo`.

Official references:

- [Skills](https://hermesagent.com/docs/user-guide/features/skills)
- [`hermes skills` commands](https://hermesagent.com/docs/reference/cli-commands#hermes-skills)

## Disable skills

```sh
pnpm hermes:agent:skills hermes
```

This runs:

```sh
docker exec -it hermes hermes skills config
```

Choose all platforms or one, such as Slack, then uncheck the skills you do not need. If you changed anything, restart the agent:

```sh
pnpm hermes:agent:restart hermes
```

Then start a new Slack thread. Existing threads may keep the old skill list.

### Another profile

Each profile has its own skill list. Without `-p`, the command changes the agent's `default` profile. To change another one:

```sh
pnpm hermes:agent:skills hermes -p hermes-engineer
```

The restart command is the same, because the profiles share a container.

### Skills to keep on `default`

| Skill | Why |
| --- | --- |
| `hermes-agent` | Help with Hermes itself. Hermes v1.1.2 keeps it on even if you uncheck it |
| `hermes-github-release-slack` | Release announcements |
| `sdlc-review` | Kanban reviews |

## What it changes

The picker writes to that profile's `config.yaml`:

```yaml
skills:
  disabled: [skill-a]      # off on all platforms
  platform_disabled:
    slack: [skill-b]       # also off on Slack
```

The skill files stay on disk. To turn a skill back on, run the picker again, check it, and restart.

Saving a list for one platform also copies the skills that are off everywhere into it. If a skill stays off there after you turn it on for all platforms, turn it on for that platform too.

## Delete skills instead

Disabling is enough in most cases. For another profile, add `-p <profile>` after the agent name in these commands.

To delete one skill that was installed from the skills hub:

```sh
pnpm hermes:agent:cli modulo skills uninstall <skill>
```

This does not work for the skills that come with Hermes. Those can only be deleted together:

| Command | What it does |
| --- | --- |
| `pnpm hermes:agent:cli modulo skills opt-out` | Stops Hermes from adding its bundled skills in the future. Deletes nothing |
| `pnpm hermes:agent:cli modulo skills opt-out --remove` | Also deletes **all** unmodified bundled skills, after asking |
| `pnpm hermes:agent:cli modulo skills opt-in --sync` | Undoes the opt-out and adds the bundled skills again |

`--remove` does not let you pick skills, and can delete `hermes-agent` and `sdlc-review`. It keeps skills you edited, installed from the hub, or wrote yourself.

Restart the agent after deleting or restoring skills.
