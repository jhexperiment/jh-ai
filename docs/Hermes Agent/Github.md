# GitHub App access for a Hermes agent

Gives a Hermes agent git access to only the repositories you choose, using one-hour tokens and its own bot identity. The agent pushes branches and opens pull requests; a human merges.

For `hermes-engineer` and `hermes-reviewer` on `jh-ai`, use the setup in [Git Access](Git%20Access.md#github-setup) instead. It uses two Apps with fewer permissions.

**For a sandboxed agent, use [Agent Vault](Agent%20Vault.md) instead.** This setup keeps the App's key in the Hermes container, where a sandbox cannot use it. Agent Vault uses a separate GitHub account rather than an App. Protect `main` first either way: see [What to do first](Agent%20Vault.md#what-to-do-first).

## 1. Register the app

Go to **Settings → Developer settings → GitHub Apps → New GitHub App**. If an organization owns the repos, start from that organization's settings.

- **Name:** something unique, such as `jh-hermes-agent` (34 characters maximum)
- **Homepage URL:** your GitHub profile is fine
- **Webhook:** uncheck **Active**
- **Callback URL, OAuth and device flow:** leave blank or off
- **Repository permissions:**
  - Contents: Read & write
  - Pull requests: Read & write
  - Metadata: Read-only (default)
  - Workflows: No access, so the agent can't change GitHub Actions files
- **Where can this app be installed:** Only on this account

## 2. Generate the private key

1. On the app's settings page, note the **App ID**.
2. Under **Private keys**, click **Generate a private key**. A `.pem` file downloads.

Never paste the key into Slack or commit it to a repo.

## 3. Install the app on your repos

1. Click **Install App**, then **Only select repositories**, and pick them.
2. Note the **Installation ID**: the number at the end of the resulting URL (`/installations/12345678`).

## 4. Protect `main`

In each repo, go to **Settings → Rules → Rulesets** and create a branch ruleset for `main`:

- Require a pull request with one approval
- Block force pushes
- Restrict deletions
- Leave the app off the bypass list

Private repos need a paid GitHub plan for rulesets.

## 5. Copy the key to the Hermes container

Run the `pnpm hermes:github:*` commands from the repository root. Pass the service name from `docker/hermes/docker-compose.yml` first: `hermes` for the original install, or an agent such as `modulo`. The container must be running.

```bash
pnpm hermes:github:key modulo ~/Downloads/key.pem
```

This saves the key as `/opt/data/github-app/key.pem`, readable only by the `hermes` user. Then delete the downloaded copy.

## 6. Connect git

Pass the App ID and Installation ID. Neither is secret.

```bash
pnpm hermes:github:connect modulo YOUR_APP_ID YOUR_INSTALLATION_ID
```

The command:

- Writes the IDs to `/opt/data/github-app/app.json`.
- Installs [`scripts/git-credential-hermes-app.py`](../../scripts/git-credential-hermes-app.py), which creates a one-hour token each time git needs one.
- Looks up the bot's name and ID on GitHub. If that fails, it stops before changing any git settings.
- Tells git to use the helper for `https://github.com` only, and sets the bot as the commit author.
- Lists the repos and permissions the agent has.

The git settings go in `/opt/data/home/.gitconfig`, because Hermes terminal commands use `/opt/data/home` as their home directory. No restart is needed.

`GITHUB_APP_*` entries in Hermes' `.env` won't work for this, because Hermes strips them from terminal commands. That is why the helper has its own config file.

## 7. Verify

```bash
pnpm hermes:github:check modulo
```

- The output should list only the repos and permissions you chose.
- Clone a repo over HTTPS (`https://github.com/OWNER/REPO.git`), push a test branch, and open a PR.
- Confirm that a direct push to `main` is rejected.

The commands have been tested against a mock GitHub API, not yet against the real one.

## Disconnect

```bash
pnpm hermes:github:disconnect modulo
```

This deletes `/opt/data/github-app` and removes the git settings from the container. The key stays valid until you delete it in the app's settings on GitHub.

## Command reference

| Command                                                           | What it does                                                        |
| ----------------------------------------------------------------- | ------------------------------------------------------------------- |
| `pnpm hermes:github:key <service> <key.pem>`                      | Copy the private key into the container, replacing any existing one |
| `pnpm hermes:github:connect <service> <app-id> <installation-id>` | Install the credential helper and set the bot's git identity        |
| `pnpm hermes:github:check <service>`                              | List the repos and permissions the agent has                        |
| `pnpm hermes:github:disconnect <service>`                         | Remove the key, helper, and git settings                            |

## Security notes

- **Main risk:** when Hermes runs commands locally, the agent can read the private key, which doesn't expire. Anyone who gets it can create tokens for the installed repos until you delete the key.
- **Stronger option:** keep the key in a separate service that gives Hermes only the one-hour tokens. [Agent Vault](Agent%20Vault.md) does something similar for sandboxed agents, but cannot use a GitHub App yet.
- **If the key leaks:** generate a new key in the app's settings, copy it in with `pnpm hermes:github:key`, then delete the old key there.
- **To cut off access entirely:** suspend or uninstall the app from the account's **Installed GitHub Apps** page.
- **Multiple agents:** use a separate app for each one, so you can revoke them independently.
