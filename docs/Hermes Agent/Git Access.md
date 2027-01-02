# Git Access for Hermes Agents

Gives a Hermes profile chosen Git actions on its mounted project, while the [`.git` block](Installation.md#block-git-in-mounted-projects) keeps the folder closed to its shell.

There are two parts:

| Part | For | Status |
| --- | --- | --- |
| [Git tools on the live checkout](#how-it-works) | Mainly `default` | Ready to set up. Tested only on a scratch repository, see [What was tested](#what-was-tested) |
| [Pull request workflow](#pull-request-workflow) | `hermes-engineer` and `hermes-reviewer` | Planned. You can do the [GitHub setup](#github-setup) now. The rest is not built |

## How it works

```text
Agent ──shell, file tools──> sandbox VM ──> project files, .git blocked
  │
  └──chosen Git tools──────> Git MCP server in the Hermes container ──> .git
```

[`mcp-server-git`](https://github.com/modelcontextprotocol/servers/tree/main/src/git) runs in the Hermes container, which has its own mount of the project. Two settings limit it:

- **`tools.include`** lists the Git tools the agent gets. Hermes does not register the others.
- **`--repository`** refuses any other repository.

Both are in the profile's `config.yaml`, which the sandbox cannot reach. Each profile has its own config, so each can have different tools.

## Choose the tools

| Access | Tools | Use |
| --- | --- | --- |
| Read | `git_status`, `git_log`, `git_show`, `git_branch`, `git_diff`, `git_diff_staged`, `git_diff_unstaged`, `git_diff_summary` | Start here |
| Commit | `git_add`, `git_commit` | Only if you want agents to commit, with approval |
| Leave out | `git_checkout`, `git_merge`, `git_reset`, `git_create_branch` | These change your live checkout or its branches |
| Leave out | `git_remote` | Not needed for local work |

The server has no push, pull or fetch. See [Pushing](#pushing).

## Set up read access

Run these on your Mac. They set up `default` in the `hermes` container. The command that starts the server comes last, so the agent never sees the full tool list.

```sh
docker exec hermes hermes config set mcp_servers.git.tools.include '["git_status","git_log","git_show","git_branch","git_diff","git_diff_staged","git_diff_unstaged","git_diff_summary"]'
docker exec hermes hermes config set mcp_servers.git.tools.prompts false
docker exec hermes hermes config set mcp_servers.git.tools.resources false
docker exec hermes hermes config set mcp_servers.git.args '["mcp-server-git@2026.12.25","--repository","/workspace/jh-ai"]'
docker exec hermes hermes config set mcp_servers.git.command uvx
```

For another profile or agent, change these parts in every command:

| For | Start with | Repository |
| --- | --- | --- |
| `default` | `docker exec hermes hermes` | `/workspace/jh-ai` |
| `hermes-engineer` | `docker exec hermes hermes -p hermes-engineer` | `/workspace/jh-ai` |
| `hermes-reviewer`, once [added](../../profiles/hermes-reviewer/instruction.md) | `docker exec hermes hermes -p hermes-reviewer` | `/workspace/jh-ai` |
| `modulo` | `docker exec hermes-modulo hermes` | `/workspace/AI-modulo-canton-app` |
| `tidy-little-nest` | `docker exec hermes-tidy-little-nest hermes` | `/workspace/AI-tidy-little-nest` |

`3d-printing` has no project mounted, so there is nothing to connect. The engineer and reviewer will not need these tools once the [pull request workflow](#pull-request-workflow) is running, because they will use ordinary Git in their own clones.

Then restart the container with `pnpm hermes:restart`, or `pnpm hermes:agent:restart <name>` for another agent. This interrupts running work.

## Check it

1. Look at the configured servers:

   ```sh
   docker exec hermes hermes mcp list
   ```

   Expect `git` with `8 selected`. Do not use `hermes mcp test git` to check the limit: it lists all 15 tools the server offers, including the ones the agent does not get.

2. In a new Slack thread, ask the agent to show the Git status and list its `mcp__git__` tools. Expect only the eight above.
3. Check that the block is still on:

   ```sh
   pnpm hermes:sandbox:git:check hermes
   ```

## Optional: allow commits with approval

This adds a second server with only the two commit tools. `trust: untrusted` makes Hermes ask you before each call.

```sh
docker exec hermes hermes config set mcp_servers.git-write.tools.include '["git_add","git_commit"]'
docker exec hermes hermes config set mcp_servers.git-write.tools.prompts false
docker exec hermes hermes config set mcp_servers.git-write.tools.resources false
docker exec hermes hermes config set mcp_servers.git-write.trust untrusted
docker exec hermes hermes config set mcp_servers.git-write.env.GIT_AUTHOR_NAME "Hermes"
docker exec hermes hermes config set mcp_servers.git-write.env.GIT_AUTHOR_EMAIL "hermes@localhost"
docker exec hermes hermes config set mcp_servers.git-write.env.GIT_COMMITTER_NAME "Hermes"
docker exec hermes hermes config set mcp_servers.git-write.env.GIT_COMMITTER_EMAIL "hermes@localhost"
docker exec hermes hermes config set mcp_servers.git-write.args '["mcp-server-git@2026.12.25","--repository","/workspace/jh-ai"]'
docker exec hermes hermes config set mcp_servers.git-write.command uvx
```

Restart the container afterward. Before you rely on it:

- **Approve once at a time.** **Always** stops Hermes asking about that tool. YOLO mode and `approvals.mode: off` skip the question too.
- **It commits to your live checkout,** on whatever branch is checked out, and includes anything you already staged.
- **Commit hooks do not run,** so checks in `pre-commit` are skipped.
- **Use it for `default` only.** Kanban cards have nobody to approve the call.

## Pushing

These tools cannot push, so push from your Mac. `hermes-engineer` will push its own branches through the workflow below.

## Pull request workflow

**A newer plan may replace this section.** It uses Agent Vault instead of the deploy key and the two Apps. See [Agent Access Charts](Agent%20Access%20Charts.md#3-a-hermes-code-change) before you set up either.

**Status:** planned. The PR server, the new role texts and the clones do not exist yet, and nothing here has been tested. Until then, [Engineer](Engineer.md) describes how work is done and reviewed.

### The loop

1. `hermes-engineer` works in its own clone in the sandbox, on a branch such as `hermes/CARD_ID`. It pushes the branch and opens a pull request.
2. `hermes-reviewer` reviews the pull request and approves it or requests changes.
3. If changes are needed, the same Kanban card goes back to the engineer, which pushes fixes to the same pull request.
4. When nothing is left to fix, `default` posts the link in Slack and you merge.

"Nothing left to fix" means no bugs, security problems or unmet acceptance criteria. Style alone does not send work back. After six rounds, the reviewer asks you instead of continuing.

### How it is limited

| Limit | Enforced by |
| --- | --- |
| The engineer cannot push to `main` | A GitHub ruleset that lets only you update it. The engineer's deploy key works for this repository only and is not on the bypass list |
| Neither agent can merge | Pull request actions go through a small MCP server in the Hermes container, which has no merge tool. Its GitHub Apps have read-only **Contents**, and [merging needs write](https://docs.github.com/en/rest/pulls/pulls#merge-a-pull-request) |
| The engineer cannot approve its own work | Each profile has its own GitHub App, and GitHub does not let an author approve their own pull request |
| Your checkout stays closed | The `.git` block stays on. The agents use their own clones |

### GitHub setup

`jh-ai` is private. Rulesets on private repositories need GitHub Pro or higher, which we have. Keep this order, so `main` is protected before the engineer has a key.

#### 1. Turn off Actions

In the repository, go to **Settings → Actions → General** and choose **Disable actions**. We do not use them, and a workflow pushed to a branch would run with a token of its own. For a repository that needs them, see [Repositories that use GitHub Actions](Agent%20Vault.md#repositories-that-use-github-actions).

#### 2. Protect `main`

Go to **Settings → Rules → Rulesets → New branch ruleset**:

- **Enforcement status:** Active
- **Target branches:** the default branch
- **Rules:** Restrict updates, Restrict deletions, Block force pushes
- **Bypass list:** only **Repository admin**, set to **Always allow**, so you can still push directly

GitHub may not offer your own user in this list. In a repository on your personal account, you are the only admin, and collaborators are not admins, so the role covers only you. Do not add **Maintain**, **Write**, **Deploy keys** or any Copilot or GitHub agent.

**Do not combine this with a deploy key that has write access.** GitHub says [these keys](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys) can act like an admin, so the role might let the key through. Agent Vault does not use one.

Then limit agents to `hermes/*` branches, so they cannot change your other ones. Add a second branch ruleset:

- **Enforcement status:** Active
- **Target branches:** all branches, excluding `hermes/*`
- **Rules:** Restrict creations, Restrict updates, Restrict deletions
- **Bypass list:** the same as above

You can still push to any branch, because you are on both bypass lists. Your own pushes therefore do not show whether the rules work. Neither ruleset has been tested yet. Test them with the agents' account: pushing to `main` or to a new branch outside `hermes/` must fail.

#### 3. Create two GitHub Apps

Create one for each agent, such as `jh-hermes-engineer` and `jh-hermes-reviewer`. Follow steps 1 to 3 of [GitHub App access](Github.md), with these differences:

- **Contents:** Read-only, on both. **Pull requests** stays Read & write.
- **Repositories:** only `jh-ai`.
- **Private keys:** keep the `.pem` files on your Mac, outside `~/Projects/jh-ai`, because the sandbox can read that folder.
- **Stop after step 3.** Do not run `pnpm hermes:github:key` or `connect`, which support only one App per container.

Note each App ID and Installation ID. They are not secret.

#### 4. Create the engineer's deploy key

On your Mac. The private key stays in the sandbox, and the second command prints the public key:

```sh
orb -m hermes-sandbox -u agent ssh-keygen -t ed25519 -N "" -C hermes-engineer -f /home/agent/.ssh/jh-ai-deploy
orb -m hermes-sandbox -u agent cat /home/agent/.ssh/jh-ai-deploy.pub
```

In the repository, add the public key under **Settings → Deploy keys** and select **Allow write access**.

#### 5. Add the reviewer

If `hermes-reviewer` is not live yet, follow its [instructions](../../profiles/hermes-reviewer/instruction.md), but skip the test card in step 8. Its role text will change for pull requests, so you will copy `SOUL.md` again later.

#### 6. Push your work

Push what the engineer needs to `main`. Its clone contains only what is on GitHub.

#### 7. Hand over

Give `default` the `OWNER/REPO` name and both pairs of IDs. Do not send the private keys.

### Still to build

- The PR server: open, read, comment on and review pull requests, without a merge tool
- A place in the container for two App keys, one for each profile
- New role texts for the engineer and reviewer, including the six-round limit (now three)
- Clones in the sandbox, and how cards use them
- Updates to [Engineer](Engineer.md) once it works

Then test it with one small card. Pushing to `main` with the deploy key and merging with either App must both fail.

### Remaining risks

- **Shared sandbox:** the engineer, the reviewer and `default` use the same Linux user. Each can read the deploy key and change the others' clones, so your merge is the real check.
- **Shared container:** the App keys will be in the Hermes container, where `browser_exec`, plugins and other MCP servers also run.
- **Read before you run:** a merged change can still contain scripts that run on your Mac. Review the pull request first.

To cut off access, delete the deploy key and uninstall both Apps on GitHub.

## Limits of the Git tools

- **The container is not covered by the block.** `browser_exec`, plugins and other MCP servers run there and can still reach `.git` and Hermes' keys.
- **Git settings run in the container.** Commands named in `.git/config`, such as `core.fsmonitor` or filters, can run there when a tool is used. Keep the block on so the agent's shell cannot add one.
- **History is readable.** `git_show` can open any commit, including secrets that were committed and later removed.
- **Diffs are not per card.** They show everything uncommitted, including your own edits, so [reviews](Engineer.md#review) need the saved copies until the pull request workflow is running.

## Update or remove the Git tools

The version is pinned because new releases can change the tools. To update, read the [server's README](https://github.com/modelcontextprotocol/servers/tree/main/src/git), then set `args` again with the new version and restart.

To remove a server, then restart:

```sh
docker exec -it hermes hermes mcp remove git
docker exec -it hermes hermes mcp remove git-write
```

## What was tested

On 2027-01-01, in `hermes-sandbox` with the Hermes v1.1.2 source, `mcp-server-git` 2026.12.25 and a scratch repository:

- The `config set` commands above, for the default profile, gave the agent only the chosen tools.
- Status and diff worked. Another repository was refused, and so was `git_commit` through the read-only server.
- `git_add` and `git_commit` asked for approval, did nothing when denied, and worked when allowed.
- A `pre-commit` hook did not run.

This covers only the Git tools, not the pull request workflow.

Not tested: the real containers and repositories, `-p` for other profiles, and approval from Slack. If Git reports `dubious ownership` in the container, see [Team](Team.md).
