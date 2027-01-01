# Audit a Hermes Agent

`pnpm hermes:audit` shows what a Hermes profile did in a period: every recorded tool call, any secrets that appeared in its chats, and files that changed. It changes nothing in the agent.

Run it on your Mac from the repository root. The agent's container must be running.

## Run an audit

```sh
pnpm hermes:audit hermes -p hermes-engineer --since '2026-12-31 08:29' --until '2026-12-31 08:56'
```

Times are your Mac's local time. Without them, it covers the last 24 hours. Without `-p`, it covers the agent's `default` profile.

This runs `scripts/hermes-audit.py` inside the container with `docker exec`. It exports the profile's sessions to a temp folder there, compares them with the agent's secrets, and deletes the temp folder. Only the masked result is saved on the Mac, in a new folder under `~/hermes-audit`. Use `--out <folder>` to save elsewhere.

The script refuses this repo and any folder that an agent can see, using the same check as the backup. See [Refused folders](Backup.md#refused-folders) for the rules and what the check misses.

An agent that can write to this repo could change the audit scripts. Before you trust a result, check that they match a version you reviewed:

```sh
git status --short scripts/hermes-audit.* scripts/hermes-private.sh package.json
git log --oneline -- scripts/hermes-audit.* scripts/hermes-private.sh
```

## Read the result

1. **Sessions:** check that every Kanban card you expect has its own session, shown as `works on`. If one is missing, the period or the record is incomplete.
2. **Secrets in the record:** each one was sent to the model provider. Replace it, unless it is a made-up test value.
3. **To review:** read these calls in `report.txt`. A match only means the call is worth a look.
4. **`calls.txt`:** all the calls in order, with the start of each result. Read it when you need certainty.

Files are listed whoever changed them, including you and other agents.

## What it cannot show

- secrets that were encoded, split up, or replaced since
- what a script did internally
- files that were deleted, changed again later, or exist only in a sandbox VM
- history that the agent changed itself, if it had access to `/opt/data`

A clean result is good evidence, not proof. If you need certainty, replace the keys of every profile in that container.

The report can still hold private chat content. Delete its folder when you are done.
