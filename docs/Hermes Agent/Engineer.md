# Hermes-Engineer

`hermes-engineer` is a profile that does engineering work on this Hermes setup: plugins, skills, IDE extensions, the Slack gateway, Docker services, and their docs. It runs in the original `hermes` container next to `default` and has no Slack bot of its own.

For a team that builds and reviews a separate project, see [Team](Team.md).

## How work gets done

1. You ask `default` for something in Slack.
2. `default` agrees the scope with you and creates a Kanban card for `hermes-engineer`.
3. The gateway checks the board every 60 seconds and starts the engineer on the card.
4. The engineer works directly in this repo and leaves its changes uncommitted.
5. `default` reports the result in the Slack thread. You review, stage, and commit.

The engineer takes one card at a time, because its cards share this checkout. No second agent reviews the work.

## Shared knowledge

Both agents read and update this repo:

| What | Where |
| --- | --- |
| Findings about how Hermes, Slack, and the IDEs behave | [Engineering Notes](Engineering%20Notes.md) |
| Setup guides | The other files in this folder |
| Local changes to Hermes | [Modifications](Modifications.md) |

Skills, memory, and chat history stay separate for each profile. The `vscode-extensions` skill belongs to the engineer.

## Writing a card

The engineer cannot see the Slack chat, so the card has to stand alone. Include:

- The goal and numbered acceptance criteria
- Relevant files, links, and decisions already made
- What is out of scope
- Whether it may change live config or another profile. By default it may not.

Always set the workspace to this repo. Without it, the card gets an empty temporary folder:

```sh
docker exec -u hermes hermes hermes kanban create "TITLE" \
  --assignee hermes-engineer \
  --workspace dir:/workspace/jh-ai \
  --body "CARD TEXT"
```

From Slack, the same settings are `workspace_kind: dir` and `workspace_path: /workspace/jh-ai`.

Use this folder instead of a Git worktree. A worktree contains only committed files, so it would miss uncommitted work and notes.

## Commands

| To | Run |
| --- | --- |
| See all cards | `docker exec -u hermes hermes hermes kanban list` |
| Read a card | `docker exec -u hermes hermes hermes kanban show CARD_ID` |
| Read the engineer's log | `docker exec -u hermes hermes hermes kanban log CARD_ID` |
| [Audit](Audit.md) what it did | `pnpm hermes:audit hermes -p hermes-engineer` |
| Release a blocked card | `docker exec -u hermes hermes hermes kanban unblock CARD_ID` |
| Chat with the engineer directly | `docker exec -it -u hermes hermes hermes -p hermes-engineer` |
| Change its model | `docker exec -it -u hermes hermes hermes -p hermes-engineer model` |

Its role is in `~/Projects/AI/.hermes/profiles/hermes-engineer/SOUL.md`.

## Limits

- **Not isolated:** it shares the container, keys, and provider logins with `default`.
- **Mac commands:** it cannot run `pnpm`, `docker`, or OrbStack. It gives you those commands instead.
- **Approvals:** nobody is there to approve a risky command while a card runs, so Hermes blocks it by default. This includes the `execute_code` tool and recursive deletes.
