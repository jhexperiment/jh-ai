# Hermes-Engineer

`hermes-engineer` is a profile that does engineering work on this Hermes setup: plugins, skills, IDE extensions, the Slack gateway, Docker services, and their docs. It runs in the original `hermes` container next to `default` and has no Slack bot of its own.

For a team that builds and reviews a separate project, see [Team](Team.md).

## How work gets done

1. You ask `default` for something in Slack.
2. `default` agrees the scope with you and creates a Kanban card for `hermes-engineer`.
3. The gateway checks the board every 60 seconds and starts the engineer on the card.
4. The engineer works directly in this repo and leaves its changes uncommitted.
5. `hermes-reviewer` checks the work and approves it or sends it back. See [Review](#review).
6. `default` reports the result in the Slack thread. You review, stage, and commit.

The engineer takes one card at a time, because its cards share this checkout.

## Review

`hermes-reviewer` needs to be added first. Follow its [instructions](../../profiles/hermes-reviewer/instruction.md). Until then, skip step 5: leave the reviewer out of the card, and no second agent reviews the work.

The reviewer works on the same card as the engineer and does not edit this repo. It can approve, request changes, or block the card with a question for you. It asks you instead of requesting changes a fourth time.

`.git` is [blocked](Installation.md#block-git-in-mounted-projects) in the sandbox, so the agents compare copies instead of using `git diff`. The engineer saves one before it changes anything, and the reviewer saves one for each round:

```sh
sh scripts/hermes-snapshot.sh CARD_ID before
```

Copies go to `/home/agent/reviews/CARD_ID/` in the sandbox and leave out `.git`, `node_modules`, and `packages/openclaw`. Changes you make while a card is open show up in the comparison too. `default` deletes the folder after you commit.

The review catches mistakes. It is not a security boundary, because the agents share one Linux user and can change each other's files.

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
- The handover, once `hermes-reviewer` is set up:

  ```text
  Before changing anything, run: sh scripts/hermes-snapshot.sh <this card's ID> before
  If that says the copy already exists, keep it and continue.
  Finish with kanban_request_review and reviewer hermes-reviewer, not kanban_complete.
  List every changed file, the tests you ran, and what you could not test.
  ```

If another engineer card is still open, make it the parent of the new one (`parents`, or `--parent` in the CLI). The new card then waits until the first is approved, so their changes do not mix.

A card in `review` is not finished. `default` reports it once the reviewer completes or blocks it.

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

Its role is in `~/Projects/AI/.hermes/profiles/hermes-engineer/SOUL.md`. Role files and setup steps for new profiles are in [`profiles/`](../../profiles), one folder each.

## Limits

- **Not isolated:** it shares the container, keys, and provider logins with `default`.
- **Mac commands:** it cannot run `pnpm`, `docker`, or OrbStack. It gives you those commands instead.
- **Approvals:** nobody is there to approve a risky command while a card runs, so Hermes blocks it by default. This includes the `execute_code` tool and recursive deletes.
