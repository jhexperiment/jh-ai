# Use Cursor Skills from a Project Directory

Hermes reads the same `SKILL.md` format that Cursor uses, but it does not look in `.cursor/skills` on its own. Add that folder to the agent's external skill directories.

The examples use the `modulo` agent, which mounts `~/Projects/AI-modulo-canton-app` at `/workspace/AI-modulo-canton-app`. See [Agents](Agents.md) for that setup.

To turn off skills an agent does not need, see [Disable Skills](Disable%20Skills.md).

Official references:

- [External skill directories](https://hermesagent.com/docs/user-guide/features/skills#external-skill-directories)
- [Context files](https://hermesagent.com/docs/user-guide/features/context-files)

## Load the skills

```sh
pnpm hermes:agent:cli modulo config set skills.external_dirs '["/workspace/AI-modulo-canton-app/.cursor/skills"]'
pnpm hermes:agent:restart modulo
pnpm hermes:agent:cli modulo skills list
```

This writes the following to `~/Projects/AI/.hermes-modulo/config.yaml`:

```yaml
skills:
  external_dirs:
    - /workspace/AI-modulo-canton-app/.cursor/skills
```

Each skill needs `name` and `description` in its frontmatter. The project skills then appear alongside Hermes's own skills. Hermes reads the files in place, so changes in the repo carry over. If a directory does not exist, Hermes skips it without an error.

## Things to watch

- **Hermes can edit those skills.** The project is mounted read-write, so if the agent updates or deletes one of these skills, it changes the file in the repo. To review skill changes first, run `pnpm hermes:agent:cli modulo config set skills.write_approval true`. This only covers the skill tool. Direct edits through the file tools or terminal are still possible.
- **`disable-model-invocation` is ignored.** Cursor hides skills such as `vault-cubist-org-setup` from automatic use with this flag. Hermes still offers them to the agent.
- **Some steps will not run inside the container.** Several skills use `pnpm`, which is not installed in the Hermes image, and the project needs its dependencies installed. The `docker` command exists, but the container is not connected to the host Docker daemon. Add any MCP servers the skills rely on to Hermes separately.

## Other Cursor files

| File | How Hermes handles it |
| --- | --- |
| `AGENTS.md` | Loaded as the project context when `terminal.cwd` points at the project |
| `.cursor/rules/*.mdc` | Skipped when `AGENTS.md` is present |
| `.cursor/commands` | Not loaded |
| `.cursor/agents` | Not loaded |
