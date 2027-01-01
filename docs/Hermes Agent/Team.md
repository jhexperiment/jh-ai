# Run a Team of Profiles in One Hermes Container

This guide sets up a small team of Hermes profiles that share one container and pass work to each other on a Kanban board. The examples use the `modulo` agent and its project, `AI-modulo-canton-app`.

Use a team when you want work planned, built, and checked by separate roles. For small jobs, a single agent is simpler and uses fewer model calls.

The idea and roles come from [hermes-hive-ops](https://github.com/rohitxsh/hermes-hive-ops). That kit is built around systemd and Discord, so this guide uses only features built into Hermes.

**Status:** profile cloning, the board, worktree creation, and the `dev` to `qa` handoff were checked with the CLI on Hermes v1.1.2 in a throwaway install. A full run with models, Slack, and a sandbox has not been tested. Start with one small card.

Run the commands from the repository root. The container must be running.

Official references:

- [Profiles](https://hermesagent.com/docs/user-guide/profiles)
- [Kanban](https://hermesagent.com/docs/user-guide/features/kanban)

## Contents

- [How it works](#how-it-works)
- [What is shared](#what-is-shared)
- [Before you start](#before-you-start)
- [1. Create the profiles](#1-create-the-profiles)
- [2. Give each profile its role](#2-give-each-profile-its-role)
- [3. Set up the board](#3-set-up-the-board)
- [4. Try one card](#4-try-one-card)
- [5. Review and merge](#5-review-and-merge)
- [Day to day](#day-to-day)
- [Add more roles](#add-more-roles)
- [Remove the team](#remove-the-team)
- [Troubleshooting](#troubleshooting)

## How it works

| Role | Profile | Job |
| --- | --- | --- |
| Product lead (`pm`) | `default` | Talks with you in Slack, writes the cards, and reports back |
| Engineer | `dev` | Implements one card at a time in its own Git worktree |
| Verifier | `qa` | Tests the work against the card, then passes it or sends it back |

1. You ask for something in Slack. `pm` agrees the scope with you and creates a card for `dev`.
2. The gateway checks the board every 60 seconds and starts `dev` on the card.
3. `dev` commits its work on the card's branch and requests a review from `qa`.
4. `qa` checks the same card in the same worktree. It either completes the card or returns it to `dev` with findings.
5. You review the branch and merge it. No agent merges.

The profiles do not chat with each other. Everything the next role needs has to be on the card.

## What is shared

| Shared by the whole team | Separate for each profile |
| --- | --- |
| Container, gateway, and Kanban board | `SOUL.md`, memory, skills, and sessions |
| Memory and CPU limit | Config and default model |
| Project folder | `.env` file |
| Sandbox VM, if you use one | Chat channels |

Other agents, such as `hermes` and `tidy-little-nest`, have their own containers and boards. They cannot see this team's cards.

Profiles in one container are not isolated from each other. Assume any of them could read the others' keys. Give an agent with sensitive access [its own container](Docker.md) instead.

## Before you start

- **Agent:** `modulo` runs in its own container and answers in Slack. See [Docker](Docker.md) and [Slack Setup](Slack%20Setup.md).
- **Project:** it is mounted at `/workspace/AI-modulo-canton-app` and has at least one commit.
- **Sandbox (recommended):** set it up for `modulo` before creating the profiles, so they copy its settings. See [Run commands in a sandbox VM](Installation.md#optional-run-commands-in-a-sandbox-vm).

### One sandbox for the team

[Installation](Installation.md#one-sandbox-per-agent) gives every agent its own sandbox. A team is the exception: its profiles work on the same project and hand over the same files, so they share `hermes-sandbox-modulo`.

**Mount the project in the sandbox. Do not clone it there.** Hermes creates each card's worktree from the container, so a separate clone in the sandbox would not contain it. The path must be `/workspace/AI-modulo-canton-app` in both places. The [mount risks](Installation.md#give-the-sandbox-a-project) still apply: review the agents' changes before running project scripts on your Mac.

The sandbox also needs Git, the project's tools, and a Git identity for commits. Install Git from the sandbox's root shell, then set the identity:

```sh
orb -m hermes-sandbox-modulo -u agent git config --global user.name "Modulo team"
orb -m hermes-sandbox-modulo -u agent git config --global user.email "YOUR_EMAIL"
orb -m hermes-sandbox-modulo -u agent git -C /workspace/AI-modulo-canton-app status
```

If the last command reports `dubious ownership`, fix that before continuing. See [Troubleshooting](#troubleshooting).

## 1. Create the profiles

`default` already exists and becomes `pm`. Create the other two as copies of it:

```sh
pnpm hermes:agent:cli modulo profile create dev --clone --no-alias \
  --description "Implements one Kanban card at a time and commits it for review"
pnpm hermes:agent:cli modulo profile create qa --clone --no-alias \
  --description "Independently tests finished cards against their acceptance criteria"
```

`--clone` copies the config, `.env`, `SOUL.md`, skills, and memories, including the sandbox settings. It leaves the Slack tokens out, so `dev` and `qa` do not need Slack apps. Provider logins are shared with `default`.

Check that all three profiles run commands in the same place:

```sh
pnpm hermes:agent:cli modulo config get terminal.backend
pnpm hermes:agent:cli modulo -p dev config get terminal.backend
pnpm hermes:agent:cli modulo -p qa config get terminal.backend
```

With a sandbox, expect `ssh` three times. If you add or change the sandbox later, switch `modulo` first, then switch each profile onto that same sandbox:

```sh
pnpm hermes:sandbox:switch modulo
pnpm hermes:sandbox:switch modulo -p dev --shared
pnpm hermes:sandbox:switch modulo -p qa --shared
```

To give a role a different model, run the wizard for that profile:

```sh
pnpm hermes:agent:cli modulo -p qa model
```

## 2. Give each profile its role

Edit these files on your Mac. The copies in `dev` and `qa` still describe the original agent, so replace any role text in them:

| Role | File |
| --- | --- |
| `pm` | `~/Projects/AI/.hermes-modulo/SOUL.md` |
| `dev` | `~/Projects/AI/.hermes-modulo/profiles/dev/SOUL.md` |
| `qa` | `~/Projects/AI/.hermes-modulo/profiles/qa/SOUL.md` |

Keep facts about the project, such as build and test commands, in its `AGENTS.md`. Commit that file, because a worktree contains only committed files.

### pm

```markdown
## Role: product lead for AI-modulo-canton-app

- You are the team's contact in Slack. Agree the goal and scope with the user before creating work.
- Create one Kanban card per outcome, assigned to `dev`. Keep cards small enough to review in one sitting.
- Always create code cards with `workspace_kind: worktree` and `workspace_path: /workspace/AI-modulo-canton-app`.
- Every card stands alone: the goal, numbered acceptance criteria, relevant files, what is out of scope, and decisions already made. The other profiles cannot see this chat.
- When one card needs another's code, tell the user to merge the first before you create the second.
- Get the user's approval before creating cards for major features, data changes, security, or anything that costs money.
- Do not write application code. Do not merge, push, or deploy.
- When a card is done, report what changed, what `qa` verified, and the branch to review. Done means ready for the user to merge, not live.
- When a card is blocked, ask the user one clear question, add the answer to the card, then unblock it.
```

### dev

```markdown
## Role: engineer for AI-modulo-canton-app

- Work only on the assigned card, in its worktree. Read the card and the project's AGENTS.md first.
- Follow the acceptance criteria. If something is unclear and would change the result, block the card with one question.
- Install dependencies in the worktree if they are missing. Run the project's checks before handing over.
- Commit everything to the card's branch. Never commit secrets. Do not push, merge, or change other branches.
- Finish with `kanban_request_review` and reviewer `qa`, not `kanban_complete`. Include the commit, what changed, the checks you ran, and anything you could not test.
- When `qa` requests changes, reproduce each finding, fix it, commit, and request review again.
```

### qa

```markdown
## Role: independent verifier for AI-modulo-canton-app

- Judge the work against the card's acceptance criteria, not the engineer's summary. Assume it is broken until you have seen it work.
- Read the whole diff against the base branch. Run the project's checks and test edge cases, errors, and unsafe input.
- Do not fix the code yourself.
- Problems: comment with numbered findings and how to reproduce them, then use `kanban_request_changes`.
- Passed: use `kanban_complete` with the exact commit, what you tested, and what you could not test.
- From the third review round, send work back only for security problems, data loss, crashes, or unmet criteria. List the rest as follow-ups.
- If serious problems remain after five rounds, use `kanban_block` and ask for a human decision.
```

## 3. Set up the board

The board already exists in the container. Let `pm` manage it from Slack, set the project as the default folder, and limit how many cards run at once:

```sh
pnpm hermes:agent:cli modulo tools enable kanban --platform slack
pnpm hermes:agent:cli modulo kanban boards set-default-workdir default /workspace/AI-modulo-canton-app
pnpm hermes:agent:cli modulo config set kanban.max_in_progress 1
```

`dev` and `qa` get the Kanban tools automatically when they start on a card. Start with one card at a time, because the container is limited to 4 GB of memory and 2 CPUs. Raise the limit to `2` once that works.

Keep the worktrees out of `git status`. This applies only to your checkout:

```sh
echo '.worktrees/' >> ~/Projects/AI-modulo-canton-app/.git/info/exclude
```

Restart the container and check that all three profiles are listed:

```sh
pnpm hermes:agent:restart modulo
pnpm hermes:agent:cli modulo kanban assignees
```

Start a new Slack thread afterward. Existing threads keep their old tools.

## 4. Try one card

Create the first card yourself, so you test the board before involving Slack:

```sh
pnpm hermes:agent:cli modulo kanban create "Fix one typo in the README" \
  --assignee dev \
  --workspace worktree:/workspace/AI-modulo-canton-app \
  --body "Acceptance criteria: 1. One real typo in README.md is fixed. 2. No other file changes."
```

Always set the workspace. Without it, the card gets an empty temporary folder instead of the project, even though the board has a default folder.

Follow it with the ID that command prints:

```sh
pnpm hermes:agent:cli modulo kanban watch
pnpm hermes:agent:cli modulo kanban show CARD_ID
```

Expect the card to go from `ready` to `running` with `dev`, then to `review` with `qa`, then to `done`. In the card's history, check that `qa` made the final decision.

If you use a sandbox, also create a card that asks `dev` to report `hostname; whoami; pwd`. Expect the sandbox name, `agent`, and a folder under `/workspace/AI-modulo-canton-app/.worktrees/`.

Then ask for something small in Slack and check that `pm` creates the card correctly.

## 5. Review and merge

Each card's work is on a branch named `wt/CARD_ID` in your normal checkout. Review it on your Mac:

```sh
cd ~/Projects/AI-modulo-canton-app
git log --oneline main..wt/CARD_ID
git diff main...wt/CARD_ID
```

Then merge it locally, or push the branch and open a pull request:

```sh
git push -u origin wt/CARD_ID
```

Git refuses to switch to a branch that a worktree is using. To run the code, make your own branch from it:

```sh
git switch -c review/CARD_ID wt/CARD_ID
```

Do not run `git worktree prune` on your Mac. The worktrees are registered under `/workspace/...`, which does not exist there, so Git would treat them as deleted.

**Letting agents push:** the [GitHub App setup](Github.md) stores its key and helper in the container. A sandboxed profile cannot use them, so you push the branches. Without a sandbox, `dev` can push after you connect the app and change its role text.

## Day to day

| To | Run |
| --- | --- |
| See all cards | `pnpm hermes:agent:cli modulo kanban list` |
| Read a card and its history | `pnpm hermes:agent:cli modulo kanban show CARD_ID` |
| Read a worker's log | `pnpm hermes:agent:cli modulo kanban log CARD_ID` |
| Add information | `pnpm hermes:agent:cli modulo kanban comment CARD_ID "TEXT"` |
| Release a blocked card | `pnpm hermes:agent:cli modulo kanban unblock CARD_ID` |
| Stop new cards from starting | `pnpm hermes:agent:cli modulo config set kanban.dispatch_in_gateway false`, then restart |

- **Cost:** every role makes its own model calls, and each review round adds more.
- **Approvals:** nobody is there to approve a risky command while a card runs, so Hermes blocks it by default. Do those steps yourself instead of turning approvals off.
- **Worktrees:** Hermes keeps a finished worktree while it has uncommitted or unpushed work. After merging, remove it from the container, where its path exists:

  ```sh
  docker exec -u hermes hermes-modulo git -C /workspace/AI-modulo-canton-app worktree remove .worktrees/CARD_ID
  ```

## Add more roles

Add a role when `pm` or `dev` regularly struggles with that work, not to have more agents.

| Role | Add it when | Until then |
| --- | --- | --- |
| `architect` | Work involves a database, an API, or security decisions | `dev` plans it on the card |
| `design` | Features need new screens | `pm` describes the screens |
| `devops` | Releases become regular work | You release |

Create the profile as in step 1, write its `SOUL.md`, then tell `pm` when to use it. The hermes-hive-ops [role templates](https://github.com/rohitxsh/hermes-hive-ops/tree/main/setup/examples/roles) are a useful starting point. Remove their references to Discord and the kit's own commands.

## Remove the team

Deleting a profile permanently removes its memory, sessions, and config. Finish or archive its cards first:

```sh
pnpm hermes:agent:cli modulo profile delete dev
pnpm hermes:agent:cli modulo profile delete qa
pnpm hermes:agent:cli modulo tools disable kanban --platform slack
pnpm hermes:agent:restart modulo
```

Then remove the `pm` role from `~/Projects/AI/.hermes-modulo/SOUL.md`. Branches and worktrees stay in the project.

Do not use `pnpm hermes:agent:delete-profile` here. It deletes profiles from the original `hermes` container.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| A card stays in `ready` | Check that the container is running, the assignee is listed by `kanban assignees` and in `kanban.dispatch_profiles` if [you set it](Installation.md#keep-new-profiles-off-kanban), and another card is not using the limit. |
| A card is blocked as soon as it starts | Run `kanban show CARD_ID` and read the last error. For worktree errors, check that the project path is a Git repository with a commit. |
| `dev` cannot find the project | The card has a temporary workspace. Create it again with `--workspace worktree:/workspace/AI-modulo-canton-app`. |
| The worktree is missing in the sandbox | Mount the project at the same path as in the container. A clone does not work with this setup. |
| Git reports `dubious ownership` | As the user that sees the error, run `git config --global --add safe.directory '*'`. Use this only in the sandbox or container, not on your Mac. |
| Packages or `.env` are missing in a worktree | A worktree contains only committed files. Install packages in it, and give the agents test values, not real secrets. |
| `dev` finishes without a review | It used `kanban_complete`. Check its `SOUL.md`, then create a new card for `qa` to check the branch. |
| `pm` has no Kanban tools in Slack | Repeat the `tools enable` command in step 3, restart, and start a new thread. |
| Commands run in the container instead of the sandbox | Check `terminal.backend` for that profile, as in step 1. |
