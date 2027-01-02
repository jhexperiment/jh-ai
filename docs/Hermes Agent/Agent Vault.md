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
| 7 | No changes |
| 8 | No changes |
| 9 | Skip **Check pushing** |

**Do steps 7 and 8 when no cards are running.** They affect all three profiles in the sandbox. After step 7 they have no access until step 8 is done. Step 8 restarts Hermes and limits them to GitHub and the hosts from step 2. If the checks in step 9 fail and you need the agents back, [undo it](#undo-it).

To allow pushing later, create the agents' account and its classic token (step 5), replace the token in Infisical, and delete the read-only one on GitHub. Then run the push tests in step 9.

### Steps

Steps 1 to 4 are done once. Repeat the rest for each agent. Run all commands on your Mac, from the repository root.

## 1. Start Infisical

The containers are defined in [`docker/infisical/docker-compose.yml`](../../docker/infisical/docker-compose.yml). Their keys and tokens go in `~/.config/agent-vault`, outside the repository, because agents can read it.

**Agents that can write to `jh-ai` can also change that file and `scripts/infisical.sh`**, which run on your Mac and can reach the keys. Before you run an `infisical:*` command, check `git status` and `git diff docker/infisical scripts/infisical.sh package.json`.

First keep Docker ports off your local network, because agents send their session token to the proxy unencrypted:

```sh
orb config set docker.expose_ports_to_lan false
```

**This applies to every container on the Mac.** If you open one from another device, that stops working. The Hermes ports are already limited to the Mac.

Create the keys and passwords. This stops instead of replacing files that already exist:

```sh
pnpm infisical:setup
```

This runs:

```sh
umask 077
mkdir -p ~/.config/agent-vault
chmod 700 ~/.config/agent-vault
DB_PASSWORD=$(openssl rand -hex 32)

cat > ~/.config/agent-vault/db.env <<EOF
POSTGRES_USER=infisical
POSTGRES_DB=infisical
POSTGRES_PASSWORD=$DB_PASSWORD
EOF

cat > ~/.config/agent-vault/infisical.env <<EOF
ENCRYPTION_KEY=$(openssl rand -base64 32)
AUTH_SECRET=$(openssl rand -base64 32)
INSTANCE_SETUP_TOKEN=$(openssl rand -hex 16)
DB_CONNECTION_URI=postgres://infisical:$DB_PASSWORD@db:5432/infisical
REDIS_URL=redis://redis:6379
SITE_URL=http://localhost:8085
TELEMETRY_ENABLED=false
EOF
```

Use the script rather than pasting this. It first checks that Docker is running, and stops if either file or an Infisical database already exists.

**Save `ENCRYPTION_KEY` in your password manager now.** Without it, the database and its backups are useless. This copies it:

```sh
pnpm infisical:key:copy
```

This runs:

```sh
sed -n 's/^ENCRYPTION_KEY=//p' ~/.config/agent-vault/infisical.env | tr -d '\n' | pbcopy
```

Start everything except the proxy, which needs a token first:

```sh
pnpm infisical:start
```

This runs:

```sh
docker compose -f docker/infisical/docker-compose.yml up -d infisical
curl -fsS -m 5 http://localhost:8085/api/status
```

The first line also starts the database and Redis. The script repeats the second every two seconds until Infisical answers, and gives up after 90 failed tries. The first start takes a while, because it sets up the database.

## 2. Create the project and proxy in Infisical

1. Open <http://localhost:8085> and create the admin account. It exists only on your Mac. When asked for the setup token, paste it after running this:

   ```sh
   pnpm infisical:setup-token:copy
   ```

   This runs:

   ```sh
   sed -n 's/^INSTANCE_SETUP_TOKEN=//p' ~/.config/agent-vault/infisical.env | tr -d '\n' | pbcopy
   ```

2. On the organization overview, select **Agent Vault → New Project**. Name it `hermes`.
3. In the project, go to **Proxies → Create Proxy** and name it `mac`.
4. Under **Advanced Options**, set the traffic policy to **Service hosts only**. The default, **Any host**, could let agents reach your private network, and Infisical itself, through the proxy.
5. In **Exceptions**, add the public hosts your agents need, such as `registry.npmjs.org, pypi.org, files.pythonhosted.org`. They apply to every agent, and data can be sent to them, so keep the list short.
6. Select **Create**. Keep the dialog open, because it shows the proxy token only once. Ignore the commands it suggests.

## 3. Start the proxy

This asks for the proxy token, saves it in `~/.config/agent-vault/proxy.env`, and starts the proxy:

```sh
pnpm infisical:proxy:connect
```

After you paste the token, this runs:

```sh
(umask 077; printf 'INFISICAL_DOMAIN=%s\nINFISICAL_AGENT_VAULT_PROXY_TOKEN=%s\n' http://infisical:8080 "$TOKEN" > ~/.config/agent-vault/proxy.env)
docker compose -f docker/infisical/docker-compose.yml up -d infisical
curl -fsS -m 5 http://localhost:8085/api/status
docker compose -f docker/infisical/docker-compose.yml up -d --no-deps --force-recreate proxy
```

`$TOKEN` is the token you pasted, which is not shown. The `curl` line repeats until Infisical answers, as in step 1.

Then check the log:

```sh
pnpm infisical:proxy:logs
```

This runs:

```sh
docker logs --tail 50 agent-vault-proxy
```

## 4. Check the proxy

- In Infisical, **Proxies** shows `mac` as **Healthy**.
- This saves the proxy's certificate as `~/Downloads/ca.pem`, which step 7 needs, and shows it. The proxy returns JSON, so `python3` takes the certificate out of it. The first line should be exactly `-----BEGIN CERTIFICATE-----`:

  ```sh
  curl -fsS http://localhost:17323/_agent-vault/ca | python3 -c 'import json, sys; print(json.load(sys.stdin)["certificate"].strip())' > ~/Downloads/ca.pem
  cat ~/Downloads/ca.pem
  ```

- From another device on your network, `http://YOUR_MAC_IP:17323/_agent-vault/ca` does not load. **Stop here if it does.**

You can also download the certificate in Infisical, with the download icon next to its fingerprint on the **Proxies** page.

## 5. Add GitHub

### Create the agents' GitHub account

Do this once. GitHub allows one free [machine account](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service) next to your own, for automated work only. You are responsible for what it does.

1. Sign up at GitHub with a different email address, in a private browser window. Name it something like `jh-hermes`, and turn on two-factor authentication.
2. From your own account, open each repository and go to **Settings → Collaborators → Add people**. Invite the new account only to the repositories agents need, then accept as that account.
3. Check that it is not on the bypass list of any ruleset.

A collaborator can push branches and open pull requests. It can also merge, except where the `main` ruleset stops it, so protect every repository before you invite it.

### Create its token

**For the first, read-only Hermes setup, skip this.** Use the fine-grained token from [Start with Hermes](#start-with-hermes).

As the new account, go to **Settings → Developer settings → Personal access tokens → Tokens (classic)**. Set an expiry date and select only the `repo` scope, not `workflow`. Ticking `repo` also ticks the boxes under it, such as `repo:status` and `public_repo`. Leave them all on, because private repositories need the full `repo` scope.

It has to be a classic token, because [fine-grained tokens do not work for collaborators](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens). It covers **every repository the account can reach**, so the paths below are what keep each agent to its own.

### Add the token to Infisical

1. In Infisical, go to **Access Bundles** and create a bundle named after the team: `hermes` for the Hermes team, or `modulo` for modulo.
2. In the bundle, select **Add Service → Create New Service → GitHub**. Name it `github-hermes` or `github-modulo`.
3. On the **Details** step, check the hosts: `api.github.com, github.com, uploads.github.com, raw.githubusercontent.com`
4. In **Paths**, allow only this agent's repositories. Add these three for each one. Replace `<OWNER>` and `<REPO>` with the repository's actual owner and name, without the angle brackets:
   - `/<OWNER>/<REPO>`
   - `/<OWNER>/<REPO>.git`
   - `/repos/<OWNER>/<REPO>`

   For example, for `jhexperiment/jh-ai`:
   - `/jhexperiment/jh-ai`
   - `/jhexperiment/jh-ai.git`
   - `/repos/jhexperiment/jh-ai`

   For more repositories, add the same three paths for each one to this service. Do not create a second GitHub service, because a bundle cannot hold two services for the same hosts. The token also needs access to each repository. Protect each one first, as in [What to do first](#what-to-do-first).
5. On the **Credential** step, choose Basic with username `x-access-token`, and paste the token as the password. Git does not accept a Bearer token.

With these paths, commands that use GitHub's GraphQL API, such as `gh pr create`, are refused. The agent opens pull requests through the REST API instead:

```sh
curl -sS "https://api.github.com/repos/<OWNER>/<REPO>/pulls" \
  -d '{"title":"TITLE","head":"BRANCH","base":"main"}'
```

## 6. Create a session

1. In the project, go to **Home → Connect an agent** (if shown) **→ Infisical CLI → Get the command**.
2. In **Access bundle**, pick the team's bundle: `hermes` or `modulo`.
3. Leave **Services** and **Skills** empty. The bundle already includes its GitHub service. Services picked here are added on top of the bundle, and skills are installed only by `infisical agent-vault run`, which we do not use.
4. Use the bundle's name as the **Label**.
5. Set **Expires**: one day for the first test, about 30 days later on. Then select **Create session**.

Copy only the value after `--session-token`. It is shown once. You do not need to run the command.

## 7. Prepare the sandbox

The commands in steps 7 to 9 are for the Hermes team. For modulo, use `modulo` instead of `hermes`, and its own repository. Its sandbox is `hermes-sandbox-modulo`.

Check that the sandbox can find the proxy:

```sh
pnpm hermes:sandbox:vault:ip hermes
```

It should print an address such as `192.168.139.2`. Do not continue if it shows an error. This runs:

```sh
orb -m hermes-sandbox -u root getent ahostsv4 docker.orb.internal | awk 'NR==1 {print $1}'
```

If the firewall is already locked and the name cannot be looked up, the script uses the address in the firewall rules.

Install what the agent needs now, because `apt` stops working after step 8:

```sh
pnpm hermes:sandbox:vault:packages hermes
```

This runs:

```sh
orb -m hermes-sandbox -u root sh -c 'apt-get update && apt-get install -y git curl'
```

Copy in the certificate from step 4. The script looks for `~/Downloads/ca.pem`. If yours is somewhere else, add `--ca <file>`:

```sh
pnpm hermes:sandbox:vault:cert hermes
```

This runs:

```sh
orb -m hermes-sandbox -u root sh -c 'mkdir -p /etc/agent-vault && cat > /etc/agent-vault/ca.pem && chmod 644 /etc/agent-vault/ca.pem' < ~/Downloads/ca.pem
```

Save the session token and proxy settings in `/etc/environment`, which SSH loads for every Hermes connection. Paste the token when asked. It is not shown:

```sh
pnpm hermes:sandbox:vault:token hermes
```

This does the same as:

```sh
PROXY_IP=$(orb -m hermes-sandbox -u root getent ahostsv4 docker.orb.internal | awk 'NR==1 {print $1}')
printf 'Session token: '; read -rs AV_TOKEN; echo
printf %s "$AV_TOKEN" | orb -m hermes-sandbox -u root sh -c '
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

The normal [sandbox firewall](Installation.md#sandbox-firewall) allows the internet and blocks private addresses, including the proxy. This replaces its rules, so the sandbox can open connections only to the proxy. Otherwise the agent could skip it.

**Do this right after step 7.** Until then, the sandbox uses the proxy settings but cannot reach the proxy. It restarts the sandbox and the agent, which stops the agent's running work:

```sh
pnpm hermes:sandbox:vault:lock hermes
```

This runs:

```sh
PROXY_IP=$(orb -m hermes-sandbox -u root getent ahostsv4 docker.orb.internal | awk 'NR==1 {print $1}')
orb -m hermes-sandbox -u root sh -c 'cat > /etc/hermes-sandbox.nft.new && nft -c -f /etc/hermes-sandbox.nft.new && mv /etc/hermes-sandbox.nft.new /etc/hermes-sandbox.nft' <<EOF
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
orb restart hermes-sandbox
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

The script first checks that step 7 is done. It also checks the [`.git` block](Installation.md#block-git-in-mounted-projects), if the sandbox has one, and that the new rules loaded.

**Do not run `pnpm hermes:sandbox:firewall` on this sandbox** unless you want to undo this. It restores direct internet access without a warning.

## 9. Test it

### Check access

Give the agent and one of its private repositories:

```sh
pnpm hermes:sandbox:vault:test hermes jhexperiment/jh-ai
```

This connects to the sandbox the way Hermes does, and runs these commands there:

| Runs | Expects |
| --- | --- |
| `curl -sS -m 20 -o /dev/null -w '%{http_code}' https://api.github.com/repos/jhexperiment/jh-ai` | `200` |
| `git ls-remote https://github.com/jhexperiment/jh-ai.git HEAD` | No error |
| `curl -sS -m 20 -D - -o /dev/null https://example.com` | `X-Agent-Vault-Decision: blocked` |
| `timeout 5 bash -c "</dev/tcp/1.1.1.1/443"` | An error, because direct access is blocked |

Each line shows `OK` or `FAILED`. If one fails, see [If something fails](#if-something-fails).

### Check pushing

**Skip this while the token is read-only.** It asks before it pushes anything:

```sh
pnpm hermes:sandbox:vault:test:push hermes jhexperiment/jh-ai
```

This clones the repository into a temporary folder in the sandbox, makes an empty commit, and runs:

```sh
git push origin HEAD:refs/heads/hermes/agent-vault-test-ID   # must work
git push origin HEAD:refs/heads/agent-vault-test-ID          # the ruleset must refuse it
git push origin HEAD:refs/heads/main                         # the ruleset must refuse it
git push origin :refs/heads/hermes/agent-vault-test-ID       # deletes the test branch
```

`ID` is a number from the current time. The script tries `main` only if the second push is refused by a ruleset. If GitHub accepts the second push, the script deletes that branch. If only the `main` ruleset fails, the empty commit ends up on `main`.

### Finish

1. In a new Slack thread, ask the agent to run `git ls-remote https://github.com/jhexperiment/jh-ai.git`.
2. Run `pnpm infisical:proxy:logs`. The requests should show as `brokered`. Session logs inside Infisical need an Enterprise license when you host it yourself.
3. Revoke the session, wait about a minute, and run `vault:test` again. Both GitHub checks should fail. Then create a longer session and [replace the token](#replace-the-session-token).

Agents should work in a clone under `/home/agent` and use `https://` remotes. Mounted projects may have their `.git` [blocked](Installation.md#block-git-in-mounted-projects), and SSH remotes no longer work.

## Everyday tasks

### Infisical commands

The containers start again with OrbStack, unless you stopped them. The commands are in [`scripts/infisical.sh`](../../scripts/infisical.sh).

#### Start

Starts Infisical and the proxy. It also applies changes to the Compose file:

```sh
pnpm infisical:start
```

Once the proxy is connected, this runs:

```sh
docker compose -f docker/infisical/docker-compose.yml up -d
curl -fsS -m 5 http://localhost:8085/api/status
```

Before that, it leaves the proxy out, as in [step 1](#1-start-infisical). After a [move to the cloud](#move-to-the-cloud-later), it runs only `docker compose -f docker/infisical/docker-compose.yml up -d proxy`.

#### Stop or restart

Both keep the data. While the containers are stopped, locked sandboxes have no access:

```sh
pnpm infisical:stop
pnpm infisical:restart
```

This runs:

```sh
docker compose -f docker/infisical/docker-compose.yml stop
docker compose -f docker/infisical/docker-compose.yml restart
```

#### Check and open

List the containers, check that Infisical answers, and open it in the browser:

```sh
pnpm infisical:ps
pnpm infisical:status
pnpm infisical:open
```

This runs:

```sh
docker compose -f docker/infisical/docker-compose.yml ps -a
curl -fsS -m 5 http://localhost:8085/api/status
open http://localhost:8085
```

#### Logs

Show the last 50 lines. The `:follow` commands keep watching until you press Ctrl+C:

```sh
pnpm infisical:logs
pnpm infisical:logs:follow
pnpm infisical:proxy:logs
pnpm infisical:proxy:logs:follow
```

This runs:

```sh
docker logs --tail 50 agent-vault-infisical
docker logs --tail 50 -f agent-vault-infisical
docker logs --tail 50 agent-vault-proxy
docker logs --tail 50 -f agent-vault-proxy
```

### Replace the session token

Do this before the session expires, or the agent loses access. Create a session (step 6), then save its token and restart. For the Hermes team, use `hermes` instead of `modulo`:

```sh
pnpm hermes:sandbox:vault:token modulo
pnpm hermes:sandbox:restart modulo
pnpm hermes:agent:restart modulo
```

See steps [7](#7-prepare-the-sandbox) and [8](#8-lock-the-firewall) for what these run.

### Add another API

Add a service to the agent's bundle. Running sessions for that bundle get it within about a minute. If a tool will not start without a key, give it a fake one, such as `GH_TOKEN=agent-vault` for `gh`. The proxy replaces it.

### Add another agent

Invite the GitHub account to the agent's repositories, then repeat steps 5 to 9 with a new token, and its own bundle, paths and session. All agents appear on GitHub as the same account. Use the names from [One sandbox per agent](Installation.md#one-sandbox-per-agent).

### Install packages with apt

Open the firewall, install them, then lock it again. The sandbox can reach the internet directly in between. Replace `PACKAGE`:

```sh
pnpm hermes:sandbox:firewall hermes
orb -m hermes-sandbox -u root sh -c 'apt-get update && apt-get install -y PACKAGE'
pnpm hermes:sandbox:vault:lock hermes
```

### Back up Infisical

Keep `ENCRYPTION_KEY` apart from the backups, such as in your password manager. Anyone with both can read your credentials.

```sh
pnpm infisical:backup
```

This runs:

```sh
umask 077
mkdir -p ~/agent-vault-backup
chmod 700 ~/agent-vault-backup
docker exec agent-vault-db pg_dump -U infisical -Fc infisical > ~/agent-vault-backup/infisical-$(date +%Y-%m-%d-%H%M%S).dump
```

If the backup fails, the script removes the unfinished file.

To restore one, use the same Infisical version and the original `ENCRYPTION_KEY`. **This replaces the current database:**

```sh
COMPOSE=docker/infisical/docker-compose.yml
docker compose -f "$COMPOSE" stop infisical proxy
docker exec agent-vault-db dropdb -U infisical --force infisical
docker exec agent-vault-db createdb -U infisical infisical
docker exec -i agent-vault-db pg_restore -U infisical -d infisical --exit-on-error < ~/agent-vault-backup/infisical-DATE.dump
pnpm infisical:start
```

### Update Infisical or the proxy

Back up first. A new Infisical version changes the database, so going back means restoring the backup. Read the [upgrade guide](https://infisical.com/docs/self-hosting/guides/upgrading-infisical), change the image version in `docker/infisical/docker-compose.yml`, then run `pnpm infisical:start`.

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
3. Connect the proxy to the cloud and paste the new proxy token. For EU Cloud, use `https://eu.infisical.com`. Agents lose access until the next step is done.

   ```sh
   pnpm infisical:proxy:connect https://app.infisical.com
   ```

   After you paste the token, this runs:

   ```sh
   (umask 077; printf 'INFISICAL_DOMAIN=%s\nINFISICAL_AGENT_VAULT_PROXY_TOKEN=%s\n' https://app.infisical.com "$TOKEN" > ~/.config/agent-vault/proxy.env)
   docker compose -f docker/infisical/docker-compose.yml up -d --no-deps --force-recreate proxy
   ```

4. Save the new proxy certificate (step 4). For each agent, repeat step 7 without `vault:packages`, run step 8, then test with step 9.
5. Delete the old GitHub tokens and stop the local Infisical. Keep its data until you are sure:

   ```sh
   docker compose -f docker/infisical/docker-compose.yml stop infisical db redis
   ```

   From then on, `pnpm infisical:start` starts only the proxy. Do not use `pnpm infisical:restart`, which would start the rest again.

What changes in the cloud:

- **Cost:** 5,000 requests with a credential are free each month, then $1 per 10,000. Without a payment method, requests are refused after that. Check [pricing](https://infisical.com/pricing).
- **Trust:** Infisical, the company, stores your GitHub tokens.
- **Logs:** session logs are included and kept for 30 days.

To run Infisical on your own cloud server instead, you can move the database backup and `infisical.env` there, which keeps the project. It then needs HTTPS and its own setup guide.

## If something fails

| Problem | Likely cause |
| --- | --- |
| `407` | The session token is missing or the proxy settings were not loaded. [Replace the session token](#replace-the-session-token). |
| `403` with `X-Agent-Vault-Decision: blocked` | No service or exception covers that host, the session ended, or, in the cloud only, the free requests ran out. The response body gives the reason. |
| `401` or `403` marked `brokered` | The GitHub token is wrong or expired, or the account was not invited to that repository. |
| `403` with `policy_blocked` | The service's paths do not include that repository or API. |
| Infisical does not load | Check `pnpm infisical:logs`. It needs the database and Redis. |
| `502` for everything | The proxy may have lost contact with Infisical for more than about five minutes. Check that Infisical is running. |
| Certificate error | The wrong certificate is in the sandbox. Rotating the proxy token also creates a new one. |
| Connection to the proxy refused or timed out | The proxy is stopped, or `docker.orb.internal` has a new address. Check `pnpm infisical:proxy:logs`. If the address changed, run `pnpm hermes:sandbox:firewall hermes` so the sandbox can look it up, then repeat steps 7 and 8. |
| The sandbox does not accept SSH | Undo step 8 with `pnpm hermes:sandbox:firewall hermes`. |

## Undo it

For modulo, use `modulo` and `hermes-sandbox-modulo` instead:

```sh
orb -m hermes-sandbox -u root sh -c 'sed -i "/^# agent-vault start/,/^# agent-vault end/d" /etc/environment; rm -rf /etc/agent-vault'
pnpm hermes:sandbox:firewall hermes
pnpm hermes:agent:restart hermes
```

The firewall script puts the normal rules back and restarts the sandbox. See [Sandbox firewall](Installation.md#sandbox-firewall). The last command runs:

```sh
docker compose -f docker/hermes/docker-compose.yml restart hermes
```

Revoke the session in Infisical and delete the GitHub token. Once no agent uses the proxy, remove everything. **This deletes Infisical's database and its `ENCRYPTION_KEY` file**, so back up first if you might need them:

```sh
docker compose -f docker/infisical/docker-compose.yml down -v
rm -r ~/.config/agent-vault
```

If other devices need your Docker ports again, set `docker.expose_ports_to_lan` back to `true`.

## Limits

- **Misuse is still possible.** A hijacked agent can do anything its session allows, including deleting or overwriting any `hermes/*` branch.
- **Only the sandbox is covered.** `browser_exec`, plugins and local MCP servers run in the Hermes container.
- **The proxy sees everything.** It can read all HTTPS traffic from the sandbox.
- **The Mac holds the secrets.** Anyone with access to your Mac account or its Docker can read the encryption key and the database.
- **No proxy, no access.** If the proxy or the Mac stops, the sandbox cannot reach anything. If only Infisical stops, access ends after about five minutes.
- **Fewer logs.** Self-hosted Infisical includes Agent Vault without a [license](https://infisical.com/docs/self-hosting/ee), but not audit logs or session logs. Use `pnpm infisical:proxy:logs`.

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
- **Not tested:** the GitHub Actions steps, the local Infisical setup, its Compose file, the `pnpm infisical:*` and `pnpm hermes:sandbox:vault:*` commands, the running proxy, backup and restore, the move to the cloud, a real push, or the Mac commands. The least certain part is whether a sandbox reaches the proxy through `docker.orb.internal`. OrbStack documents this for Linux machines, and step 9 shows whether it works here.
