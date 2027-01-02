# Agent Vault for Hermes Sandboxes

[Infisical Agent Vault](https://infisical.com/docs/documentation/platform/agent-vault/overview) lets a sandboxed agent use an API, such as GitHub, without holding its key. The agent sends requests through a proxy, and the proxy adds the real credential. Infisical itself runs on the Mac too. You can [move to the cloud](#move-to-the-cloud-later) later.

**Status:** ready to try, not yet run on the Mac. See [What was checked](#what-was-checked). Agent Vault was in preview on 2027-01-01.

For the planned setup with three teams, see [Agent Access Charts](Agent%20Access%20Charts.md). The steps below still cover one project and one proxy.

## Before you start

- **Use it for sandboxes only.** Leave the Hermes gateway out. See [Why not the gateway](#why-not-the-gateway).
- **Use a separate GitHub account for agents that push, not your own.** Your own token can bypass the `main` protection, so an agent using it could push to `main` and merge. The only exception is the read-only token in [Start with Hermes](#start-with-hermes).
- **Start with Hermes, read-only.** See [Start with Hermes](#start-with-hermes). `modulo` comes next, with a scratch repository first.
- **Deploy keys stop working in the sandbox.** These steps block SSH to GitHub. They replace the deploy key planned in [Git Access](Git%20Access.md#pull-request-workflow), so do not set up both.
- **The Hermes team shares one GitHub account.** `default`, `hermes-engineer` and `hermes-reviewer` share `hermes-sandbox`, so the reviewer cannot approve the engineer's pull requests. You approve them yourself.
- **The agent needs a working sandbox.** See [Sandbox steps](Installation.md#sandbox-steps).
- **Infisical needs resources.** Its minimum is 2 CPU cores, 4 GB of memory and 20 GB of disk, on top of what you already run in OrbStack.

```text
Hermes container ──SSH──> sandbox ──────────> Agent Vault proxy ──> GitHub
(model and Slack keys)    (session token)     (proxy token)
                                                   │
                                                   └──> Infisical on the Mac (GitHub token)
```

### What to do first

1. **Protect the repositories** the agents will use. Do this before any agent can push:
   - Turn off Actions if you do not use them, as in [Git Access](Git%20Access.md#1-turn-off-actions). If you do, follow [Repositories that use GitHub Actions](#repositories-that-use-github-actions).
   - Protect `main` and limit agents to `hermes/*` branches as in [Git Access](Git%20Access.md#2-protect-main), with only the **Repository admin** role (you) on the bypass lists. Stop after that step, and skip the Apps and deploy key that follow it. This is stricter than the ruleset in [GitHub App access](Github.md#4-protect-main): only you can merge.
2. **Skip the GitHub App** in [GitHub App access](Github.md). Agent Vault cannot use one yet. An [open pull request](https://github.com/Infisical/infisical/pull/10875) adds it, but only for repository contents, not pull requests.
3. **Start Agent Vault** with steps 1 to 4 below.
4. **Create the GitHub token** in step 5, and put it straight into Agent Vault.

### Start with Hermes

This gives `hermes-sandbox` read-only access to `jh-ai`, to find out whether the proxy works before any agent can push. Protect `jh-ai` first, as above. Then follow the steps below with these changes:

| Step | For Hermes |
| --- | --- |
| 1 to 4 | No changes |
| 5 | Skip the agents' account and the classic token. From your own account, create a **fine-grained** token for `jh-ai` only, with **Contents: Read-only** and a short expiry. It cannot push. Name the bundle `hermes` and the service `github-hermes`, and add the three paths for `jh-ai` |
| 6 | Use the `hermes` bundle and label, with a one-day expiry |
| 7 | Set `AGENT=hermes`, `CONTAINER=hermes` and `SANDBOX=hermes-sandbox`. Keep the other lines |
| Before 8 | Define `sb` from step 9 and run the two checks below |
| 8 | No changes |
| 9 | Run the three checks in the table. Skip the test branch and the push to `main` |

```sh
sb 'curl -sS -o /dev/null -w "%{http_code}\n" https://api.github.com/repos/OWNER/jh-ai'
sb 'git ls-remote https://github.com/OWNER/jh-ai.git'
```

Expect `200` and a list of branches. Do not lock the firewall until both work.

**Do steps 7 and 8 when no cards are running.** They affect all three profiles in the sandbox. Step 7 starts limiting them to GitHub and the hosts from step 2, and step 8 restarts Hermes.

To allow pushing later, create the agents' account and its classic token (step 5), replace the token in Infisical, and delete the read-only one on GitHub. Then run the push tests in step 9.

### Steps

Steps 1 to 4 are done once. Repeat the rest for each agent. Run all commands on your Mac, from the repository root.

## 1. Start Infisical

Keep these files out of `~/Projects/jh-ai`, which agents can read and change.

First keep Docker ports off your local network, because agents send their session token to the proxy unencrypted:

```sh
orb config set docker.expose_ports_to_lan false
```

**This applies to every container on the Mac.** If you open one from another device, that stops working. The Hermes ports are already limited to the Mac.

Create the keys and passwords. This stops instead of replacing files that already exist:

```sh
mkdir -p ~/.config/agent-vault && chmod 700 ~/.config/agent-vault
(
  set -euC
  umask 077
  cd ~/.config/agent-vault
  DB_PASSWORD=$(openssl rand -hex 32)
  cat > db.env <<EOF
POSTGRES_USER=infisical
POSTGRES_DB=infisical
POSTGRES_PASSWORD=$DB_PASSWORD
EOF
  cat > infisical.env <<EOF
ENCRYPTION_KEY=$(openssl rand -base64 32)
AUTH_SECRET=$(openssl rand -base64 32)
INSTANCE_SETUP_TOKEN=$(openssl rand -hex 16)
DB_CONNECTION_URI=postgres://infisical:$DB_PASSWORD@db:5432/infisical
REDIS_URL=redis://redis:6379
SITE_URL=http://localhost:8085
TELEMETRY_ENABLED=false
EOF
)
```

**Save `ENCRYPTION_KEY` in your password manager now.** Without it, the database and its backups are useless. This copies it:

```sh
sed -n 's/^ENCRYPTION_KEY=//p' ~/.config/agent-vault/infisical.env | pbcopy
```

Create the Compose file and start everything except the proxy:

```sh
cat > ~/.config/agent-vault/docker-compose.yml <<'EOF'
name: agent-vault
services:
  infisical:
    image: infisical/infisical:v0.167.32
    container_name: agent-vault-infisical
    restart: unless-stopped
    env_file: infisical.env
    environment:
      NODE_ENV: production
    ports:
      - "127.0.0.1:8085:8080"
    networks: [front, data]
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_started

  db:
    image: postgres:16-alpine
    container_name: agent-vault-db
    restart: unless-stopped
    env_file: db.env
    volumes:
      - pg_data:/var/lib/postgresql/data
    networks: [data]
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U infisical -d infisical"]
      interval: 5s
      timeout: 10s
      retries: 10

  redis:
    image: redis:7-alpine
    container_name: agent-vault-redis
    restart: unless-stopped
    command: ["redis-server", "--appendonly", "yes"]
    volumes:
      - redis_data:/data
    networks: [data]

  proxy:
    image: infisical/cli:0.46.5
    container_name: agent-vault-proxy
    restart: unless-stopped
    command: ["agent-vault", "proxy"]
    env_file:
      - path: proxy.env
        required: false
    ports:
      - "17323:17323"
    volumes:
      - proxy_data:/etc/infisical/agent-vault
    networks: [front]

# The proxy is not on the network of the database and Redis.
networks:
  front:
  data:
    internal: true

volumes:
  pg_data:
  redis_data:
  proxy_data:
EOF
docker compose -f ~/.config/agent-vault/docker-compose.yml up -d infisical
```

The first start takes a while, because it sets up the database. Wait until this prints a status:

```sh
curl -s http://localhost:8085/api/status
```

## 2. Create the project and proxy in Infisical

1. Open <http://localhost:8085> and create the admin account. It exists only on your Mac. When asked for the setup token, paste it after running this:

   ```sh
   sed -n 's/^INSTANCE_SETUP_TOKEN=//p' ~/.config/agent-vault/infisical.env | pbcopy
   ```

2. On the organization overview, select **Agent Vault → New Project**. Name it `hermes`.
3. In the project, go to **Proxies → Create Proxy** and name it `mac`.
4. Under **Advanced Options**, set the traffic policy to **Service hosts only**. The default, **Any host**, could let agents reach your private network, and Infisical itself, through the proxy.
5. In **Exceptions**, add the public hosts your agents need, such as `registry.npmjs.org, pypi.org, files.pythonhosted.org`. They apply to every agent, and data can be sent to them, so keep the list short.
6. Select **Create**. Keep the dialog open, because it shows the proxy token only once. Ignore the commands it suggests.

## 3. Start the proxy

Save the proxy token, together with the address of Infisical inside Docker:

```sh
printf 'Proxy token: '; read -rs AV_TOKEN; echo
(umask 077; printf 'INFISICAL_DOMAIN=%s\nINFISICAL_AGENT_VAULT_PROXY_TOKEN=%s\n' http://infisical:8080 "$AV_TOKEN" > ~/.config/agent-vault/proxy.env)
unset AV_TOKEN
docker compose -f ~/.config/agent-vault/docker-compose.yml up -d
docker logs agent-vault-proxy
```

## 4. Check the proxy

- In Infisical, **Proxies** shows `mac` as **Healthy**.
- `curl -s http://localhost:17323/_agent-vault/ca` prints a certificate on your Mac.
- From another device on your network, `http://YOUR_MAC_IP:17323/_agent-vault/ca` does not load. **Stop here if it does.**

On the **Proxies** page, select the download icon next to the certificate fingerprint. You need this file in step 7.

## 5. Add GitHub

### Create the agents' GitHub account

Do this once. GitHub allows one free [machine account](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service) next to your own, for automated work only. You are responsible for what it does.

1. Sign up at GitHub with a different email address, in a private browser window. Name it something like `jh-hermes`, and turn on two-factor authentication.
2. From your own account, open each repository and go to **Settings → Collaborators → Add people**. Invite the new account only to the repositories agents need, then accept as that account.
3. Check that it is not on the bypass list of any ruleset.

A collaborator can push branches and open pull requests. It can also merge, except where the `main` ruleset stops it, so protect every repository before you invite it.

### Create its token

As the new account, go to **Settings → Developer settings → Personal access tokens → Tokens (classic)**. Set an expiry date and select only the `repo` scope, not `workflow`.

It has to be a classic token, because [fine-grained tokens do not work for collaborators](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens). It covers **every repository the account can reach**, so the paths below are what keep each agent to its own.

### Add the token to Infisical

1. In Infisical, go to **Access Bundles** and create a bundle named `modulo`.
2. In the bundle, select **Add Service → Create New Service → GitHub**. Name it `github-modulo`.
3. On the **Details** step, check the hosts: `api.github.com, github.com, uploads.github.com, raw.githubusercontent.com`
4. In **Paths**, allow only this agent's repositories. Add these three for each one:
   - `/OWNER/REPO`
   - `/OWNER/REPO.git`
   - `/repos/OWNER/REPO`
5. On the **Credential** step, choose Basic with username `x-access-token`, and paste the token as the password. Git does not accept a Bearer token.

With these paths, commands that use GitHub's GraphQL API, such as `gh pr create`, are refused. The agent opens pull requests through the REST API instead:

```sh
curl -sS https://api.github.com/repos/OWNER/REPO/pulls \
  -d '{"title":"TITLE","head":"BRANCH","base":"main"}'
```

## 6. Create a session

In the project, go to **Home → Connect an agent** (if shown) **→ Infisical CLI → Get the command**. Pick the `modulo` bundle, label it `modulo`, and set an expiry: one day for the first test, about 30 days later on.

Copy only the value after `--session-token`. It is shown once. You do not need to run the command.

## 7. Prepare the sandbox

Set these in your terminal. Steps 7 to 9 use them:

```sh
AGENT=modulo
CONTAINER=hermes-modulo
SANDBOX=hermes-sandbox-modulo
CA_FILE=~/Downloads/ca.pem   # the certificate from step 4
PROXY_IP=$(orb -m "$SANDBOX" -u root getent ahostsv4 docker.orb.internal | awk 'NR==1 {print $1}')
echo "$PROXY_IP"
```

It should print an address such as `192.168.139.2`. Do not continue if it is empty.

Install what the agent needs now, because `apt` stops working after step 8:

```sh
orb -m "$SANDBOX" -u root sh -c 'apt-get update && apt-get install -y git curl'
```

Copy the certificate in:

```sh
orb -m "$SANDBOX" -u root sh -c 'mkdir -p /etc/agent-vault && cat > /etc/agent-vault/ca.pem && chmod 644 /etc/agent-vault/ca.pem' < "$CA_FILE"
```

Save the session token and proxy settings in `/etc/environment`, which SSH loads for every Hermes connection. Paste the token when asked:

```sh
printf 'Session token: '; read -rs AV_TOKEN; echo
printf %s "$AV_TOKEN" | orb -m "$SANDBOX" -u root sh -c '
  set -eu
  token=$(cat)
  [ -n "$token" ] || { echo "No token given" >&2; exit 1; }
  proxy="http://x-agent-vault:$token@$1:17323"
  ca=/etc/agent-vault/ca.pem
  sed -i "/^# agent-vault start/,/^# agent-vault end/d" /etc/environment
  {
    echo "# agent-vault start"
    for name in HTTPS_PROXY HTTP_PROXY https_proxy http_proxy; do echo "$name=$proxy"; done
    for name in SSL_CERT_FILE GIT_SSL_CAINFO CURL_CA_BUNDLE REQUESTS_CA_BUNDLE NODE_EXTRA_CA_CERTS; do echo "$name=$ca"; done
    echo "NO_PROXY=localhost,127.0.0.1"
    echo "NODE_USE_ENV_PROXY=1"
    echo "# agent-vault end"
  } >> /etc/environment
' sh "$PROXY_IP"
unset AV_TOKEN
```

The agent can read this session token. It works only through the proxy, until it expires or you revoke it.

## 8. Lock the firewall

The normal [sandbox firewall](Installation.md#sandbox-firewall) allows the internet and blocks private addresses. This replaces its rules, so the sandbox can open connections only to the proxy. Otherwise the agent could skip it.

```sh
orb -m "$SANDBOX" -u root sh -c 'cat > /etc/hermes-sandbox.nft.new && nft -c -f /etc/hermes-sandbox.nft.new && mv /etc/hermes-sandbox.nft.new /etc/hermes-sandbox.nft' <<EOF
table inet hermes_sandbox
delete table inet hermes_sandbox
table inet hermes_sandbox {
  chain output {
    type filter hook output priority 0; policy drop;
    oifname "lo" accept
    ct state established,related accept
    icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
    udp dport 67 accept
    ip daddr $PROXY_IP tcp dport 17323 accept
    reject
  }
}
EOF
pnpm hermes:sandbox:restart "$AGENT"
pnpm hermes:agent:restart "$AGENT"
```

The restarts stop the agent's running work. They load the rules and make Hermes pick up the new settings.

**Do not run `pnpm hermes:sandbox:firewall` on this sandbox** unless you want to undo this. It restores direct internet access without a warning.

## 9. Test it

This runs commands the way Hermes does:

```sh
sb() { docker exec -u hermes "$CONTAINER" ssh -i /opt/data/sandbox_key "agent@$SANDBOX.orb.local" "$@"; }
```

| Run | Expect |
| --- | --- |
| `sb 'curl -sS -o /dev/null -w "%{http_code}\n" https://api.github.com/repos/OWNER/REPO'` | `200` for your private test repository |
| `sb 'curl -sS -D - -o /dev/null https://example.com'` | `403` with `X-Agent-Vault-Decision: blocked` |
| `sb 'curl -sS -m 5 --noproxy "*" https://github.com'` | An error, because direct access is blocked |

Then clone and push a test branch:

```sh
sb 'set -e
  git config --global user.name "Hermes modulo"
  git config --global user.email "hermes@localhost"
  git clone https://github.com/OWNER/REPO.git ~/REPO
  cd ~/REPO
  git switch -c hermes/agent-vault-test
  git commit --allow-empty -m "Test Agent Vault"
  git push -u origin hermes/agent-vault-test'
```

Finally:

1. Try `git push origin HEAD:main` and `git push origin HEAD:refs/heads/not-allowed` from that clone. The rulesets should reject both.
2. In a new Slack thread, ask the agent to run `git ls-remote https://github.com/OWNER/REPO.git`.
3. Run `docker logs agent-vault-proxy`. The requests should show as `brokered`. Session logs inside Infisical need an Enterprise license when you host it yourself.
4. Revoke the session, wait about a minute, and push again. It should fail. Then create a longer session and [replace the token](#replace-the-session-token).

Agents should work in a clone under `/home/agent` and use `https://` remotes. Mounted projects may have their `.git` [blocked](Installation.md#block-git-in-mounted-projects), and SSH remotes no longer work.

## Everyday tasks

### Replace the session token

Do this before the session expires, or the agent loses access. Create a session (step 6), set the variables and run the last block of step 7, then run both restarts from step 8.

### Add another API

Add a service to the agent's bundle. Running sessions for that bundle get it within about a minute. If a tool will not start without a key, give it a fake one, such as `GH_TOKEN=agent-vault` for `gh`. The proxy replaces it.

### Add another agent

Invite the GitHub account to the agent's repositories, then repeat steps 5 to 9 with a new token, and its own bundle, paths and session. All agents appear on GitHub as the same account. Use the names from [One sandbox per agent](Installation.md#one-sandbox-per-agent).

### Install packages with apt

Run `pnpm hermes:sandbox:firewall "$AGENT"`, install them, then repeat step 8. The agent has direct internet access in between.

### Back up Infisical

Keep `ENCRYPTION_KEY` apart from the backups, such as in your password manager. Anyone with both can read your credentials.

```sh
mkdir -p ~/agent-vault-backup && chmod 700 ~/agent-vault-backup
(umask 077; docker exec agent-vault-db pg_dump -U infisical -Fc infisical > ~/agent-vault-backup/infisical-$(date +%F).dump)
```

To restore one, use the same Infisical version and the original `ENCRYPTION_KEY`. **This replaces the current database:**

```sh
COMPOSE=~/.config/agent-vault/docker-compose.yml
docker compose -f "$COMPOSE" stop infisical proxy
docker exec agent-vault-db dropdb -U infisical --force infisical
docker exec agent-vault-db createdb -U infisical infisical
docker exec -i agent-vault-db pg_restore -U infisical -d infisical --exit-on-error < ~/agent-vault-backup/infisical-DATE.dump
docker compose -f "$COMPOSE" up -d
```

### Update Infisical or the proxy

Back up first. A new Infisical version changes the database, so going back means restoring the backup. Read the [upgrade guide](https://infisical.com/docs/self-hosting/guides/upgrading-infisical), change the image version in `~/.config/agent-vault/docker-compose.yml`, then run its `up -d` command again.

## Repositories that use GitHub Actions

If you do not need Actions in a repository, [turn them off](Git%20Access.md#1-turn-off-actions) and skip this section. Otherwise, do this before an agent can push. An agent can change a script or test that a workflow runs, and that code can read any secret the job uses.

1. **Keep agents out of the workflow files.** GitHub then refuses pushes that change `.github/workflows`.
   - Classic token: do not select the `workflow` scope.
   - Fine-grained token: give **Workflows** no access, and **Actions** no access or read-only.
2. **Move deploy keys and other sensitive secrets into an environment:**
   1. Go to **Settings → Environments** and create one, such as `production`.
   2. Under deployment branches and tags, choose **Selected branches and tags** and add the branch `main`. Do not choose **Protected branches only**. It looks for branch protection rules, not rulesets, and without any it lets every branch deploy.
   3. Add the secrets there, and set `environment: production` on the deploy job.
   4. Delete the repository or organization copies. Otherwise, branches can still use them.
3. **Limit the built-in token.** Under **Settings → Actions → General → Workflow permissions**, choose read-only and turn off **Allow GitHub Actions to create and approve pull requests**. A workflow can still give itself more with `permissions:`, so check the files too.
4. **Check what starts each workflow.** Workflows that run on agent branches or pull requests should only test and build, without real secrets. Avoid `pull_request_target` and `workflow_run` where you can. They can have secrets and write access, so they must never run code from a pull request.
5. **Keep agent branches off self-hosted runners.** Otherwise, their code runs on your own server. Use GitHub-hosted runners.
6. **Wait for the tests before you merge.** You can add them to the `main` ruleset as required status checks, but they do not stop anyone on the bypass list, including you.

To check step 1, have the agent push a branch with a small change in `.github/workflows`. GitHub should refuse it.

What these steps do not cover:

- **Merging can deploy.** If a workflow deploys from `main`, your review is the last check.
- **The classic token can start and turn on workflows.** The `repo` scope allows this, including manual runs on `main`. Do not use `workflow_dispatch` for deploys in those repositories.
- **Agent pushes use Actions minutes** in private repositories.

GitHub's guides: [environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments), [Actions settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository) and [secure use](https://docs.github.com/en/actions/reference/security/secure-use). Environment secrets and branch limits in private repositories need GitHub Pro or Team. Required reviewers there need Enterprise.

## Move to the cloud later

The sandboxes only know the proxy, which stays on the Mac, so their firewall rules do not change. We found no documented way to copy an Agent Vault project to Infisical Cloud, so you create it again:

1. Sign up at [Infisical Cloud](https://app.infisical.com/signup) and repeat step 2 there, without the setup token.
2. For each agent, repeat step 5 with a new GitHub token, then step 6.
3. Repeat step 3 with the new proxy token, and `https://app.infisical.com` instead of `http://infisical:8080`. For EU Cloud, use `https://eu.infisical.com`. Agents lose access until the next step is done.
4. Download the new proxy certificate (step 4). For each agent, repeat step 7 without the `apt-get` command, run both restarts from step 8, then test with step 9.
5. Delete the old GitHub tokens and stop the local Infisical. Keep its data until you are sure:

   ```sh
   docker compose -f ~/.config/agent-vault/docker-compose.yml stop infisical db redis
   ```

   From then on, use `up -d proxy` instead of `up -d`, which would start it again.

What changes in the cloud:

- **Cost:** 5,000 requests with a credential are free each month, then $1 per 10,000. Without a payment method, requests are refused after that. Check [pricing](https://infisical.com/pricing).
- **Trust:** Infisical, the company, stores your GitHub tokens.
- **Logs:** session logs are included and kept for 30 days.

To run Infisical on your own cloud server instead, you can move the database backup and `infisical.env` there, which keeps the project. It then needs HTTPS and its own setup guide.

## If something fails

| Problem | Likely cause |
| --- | --- |
| `407` | The session token is missing or the proxy settings were not loaded. Repeat the end of step 7 and restart. |
| `403` with `X-Agent-Vault-Decision: blocked` | No service or exception covers that host, the session ended, or, in the cloud only, the free requests ran out. The response body gives the reason. |
| `401` or `403` marked `brokered` | The GitHub token is wrong or expired, or the account was not invited to that repository. |
| `403` with `policy_blocked` | The service's paths do not include that repository or API. |
| Infisical does not load | Check `docker logs agent-vault-infisical`. It needs the database and Redis. |
| `502` for everything | The proxy may have lost contact with Infisical for more than about five minutes. Check that Infisical is running. |
| Certificate error | The wrong certificate is in the sandbox. Rotating the proxy token also creates a new one. |
| Connection to the proxy refused or timed out | The proxy is stopped, or `docker.orb.internal` has a new address. Check `docker logs agent-vault-proxy`, then repeat steps 7 and 8. |
| The sandbox does not accept SSH | Undo step 8 with `pnpm hermes:sandbox:firewall "$AGENT"`. |

## Undo it

```sh
orb -m "$SANDBOX" -u root sh -c 'sed -i "/^# agent-vault start/,/^# agent-vault end/d" /etc/environment; rm -rf /etc/agent-vault'
pnpm hermes:sandbox:firewall "$AGENT"
pnpm hermes:agent:restart "$AGENT"
```

Revoke the session in Infisical and delete the GitHub token. Once no agent uses the proxy, remove everything. **This deletes Infisical's database and its `ENCRYPTION_KEY` file**, so back up first if you might need them:

```sh
docker compose -f ~/.config/agent-vault/docker-compose.yml down -v
rm -r ~/.config/agent-vault
```

If other devices need your Docker ports again, set `docker.expose_ports_to_lan` back to `true`.

## Limits

- **Misuse is still possible.** A hijacked agent can do anything its session allows, including deleting or overwriting any `hermes/*` branch.
- **Only the sandbox is covered.** `browser_exec`, plugins and local MCP servers run in the Hermes container.
- **The proxy sees everything.** It can read all HTTPS traffic from the sandbox.
- **The Mac holds the secrets.** Anyone with access to your Mac account or its Docker can read the encryption key and the database.
- **No proxy, no access.** If the proxy or the Mac stops, the sandbox cannot reach anything. If only Infisical stops, access ends after about five minutes.
- **Fewer logs.** Self-hosted Infisical includes Agent Vault without a [license](https://infisical.com/docs/self-hosting/ee), but not audit logs or session logs. Use `docker logs agent-vault-proxy`.

## Why not the gateway

Infisical has a [guide for the Hermes gateway](https://infisical.com/docs/documentation/platform/agent-vault/guides/hermes-gateway), but it does not suit our setup:

- **Slack:** we use Socket Mode, which needs WebSockets. [The proxy does not carry them](https://infisical.com/docs/documentation/platform/agent-vault/proxies#supported-connections).
- **Sandboxing:** the guide suggests `terminal.backend local` for shell commands. **Do not do this.** It moves the agent's shell back into the Hermes container.
- **Cursor models:** clients that only speak HTTP/2 fail through the proxy. We have not checked the Cursor provider.

Hermes' own [iron-proxy](https://hermesagent.com/docs/user-guide/egress/iron-proxy) is similar, but supports only the `docker` terminal backend.

## What was checked

On 2027-01-01:

- **Tested in `hermes-sandbox`:** the firewall rules, in a separate network namespace with stand-in servers. Only the proxy port stayed open, and incoming connections still worked. The `/etc/environment` edit was run on a copy.
- **Read only:** GitHub's docs on Actions, Infisical's docs, including self-hosting, CLI 0.46.5, the change that made its [GitHub template work with Git](https://github.com/Infisical/infisical/pull/8792), and OrbStack's networking docs.
- **Not tested:** the GitHub Actions steps, the local Infisical setup and its Compose file, the running proxy, backup and restore, the move to the cloud, a real push, or the Mac commands. The least certain part is whether a sandbox reaches the proxy through `docker.orb.internal`. OrbStack documents this for Linux machines, and step 9 shows whether it works here.
