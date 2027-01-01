# Agent Vault for Hermes Sandboxes

[Infisical Agent Vault](https://infisical.com/docs/documentation/platform/agent-vault/overview) lets an agent call an API without holding its key. The agent sends requests through a proxy, and the proxy adds the real credential.

**Status:** an evaluation, not a setup we run. Checked against Infisical's docs on 2027-01-01, when Agent Vault was in preview. Nothing here has been tested.

## Recommendation

- **Use it for the sandboxes** if you want agents to reach something they cannot today, such as pushing to GitHub. Start with `hermes-sandbox` and one repository.
- **Do not put the Hermes gateway behind it yet.** See [Why not the gateway](#why-not-the-gateway).
- **Otherwise, skip it.** Model and Slack keys already stay in the Hermes container, out of the [sandbox](Installation.md#optional-run-commands-in-a-sandbox-vm), so it would protect little that is exposed now.

## How it would fit

```text
Hermes container ──SSH──> hermes-sandbox ──> Agent Vault proxy ──> GitHub, other approved APIs
(model and Slack keys)    (session token)    (proxy token)
                                                  │
                                                  └──> Infisical (real credentials)
```

| Part | Our choice |
| --- | --- |
| Proxy | One shared proxy in its own container or VM. If it ran in a sandbox or Hermes container, an agent there could read its token. |
| Session | One per agent, with an expiry and only the services that agent needs. The agent can read its session token, and anyone who has the token and can reach the proxy can use that access until it expires or is revoked. |
| Traffic policy | **Service hosts only**, plus exceptions such as `registry.npmjs.org`. The default, **Any host**, forwards to anything the proxy can reach, which could include the private network that our firewall blocks. |
| Network | The proxy's port, `17323`, must not be reachable from the LAN. Agents send the session token to it unencrypted. |

### Firewall

The [sandbox firewall](Installation.md#sandbox-firewall) does the opposite of what this needs: it allows the internet and blocks private addresses. With Agent Vault, a sandbox should reach only the proxy's address and port, with direct internet access blocked. Otherwise the agent can skip the proxy. It would still have no credential, but its traffic would be neither limited nor logged.

`scripts/hermes-sandbox.sh` does not support this yet. Do not edit `/etc/hermes-sandbox.nft` by hand as a lasting fix: `pnpm hermes:sandbox:firewall` overwrites it with the open-internet rules, and its check expects the sandbox to reach `github.com` directly.

## Why not the gateway

Infisical has a [guide for the Hermes gateway](https://infisical.com/docs/documentation/platform/agent-vault/guides/hermes-gateway), but it does not suit our setup:

- **Slack:** we use Socket Mode, which needs WebSockets. [The proxy does not carry them](https://infisical.com/docs/documentation/platform/agent-vault/proxies#supported-connections), so Slack would have to bypass it and keep its real tokens.
- **Sandboxing:** to send shell commands through the proxy, the guide suggests `terminal.backend local`. **Do not do this.** It moves the agent's shell back into the Hermes container.
- **Cursor models:** clients that only speak HTTP/2 fail through the proxy. We have not checked whether the Cursor provider is one.

## Limits

- It hides credentials but does not stop misuse. A hijacked agent can still do anything its session allows, so restrict each service's HTTP methods and paths.
- `browser_exec`, plugins, and local MCP servers run in the Hermes container, so a sandbox proxy does not cover them.
- We found no GitHub App support in the pages we read. Expect to use a fine-grained token limited to specific repositories instead of the one-hour tokens from [GitHub App access](Github.md).
- On Infisical Cloud, the proxy refuses requests once the month's free requests are used up, unless you add a payment method. Check [pricing](https://infisical.com/pricing) first.
- If the proxy stops, a locked-down sandbox loses all outside access.

## Trying it

An outline for a first test, not tested commands. Use a throwaway private repository.

1. In Infisical, create an Agent Vault project and a GitHub service with a fine-grained token for that repository. Git over HTTPS uses `github.com` and the API uses `api.github.com`, so check that both are covered.
2. Create a proxy with **Service hosts only**. Run it outside the sandboxes and Hermes containers, and check that other devices on your network cannot reach port `17323`.
3. As root in `hermes-sandbox`, install `git` if it is missing, and the [Infisical CLI](https://infisical.com/docs/cli/install).
4. Allow the sandbox to reach the proxy, and block its direct internet access. For lasting use, add this to `scripts/hermes-sandbox.sh` first.
5. Create a session that expires within a day.
6. In the sandbox, clone into `/home/agent`. Do not use `/workspace/jh-ai`, where `.git` can be [blocked](Installation.md#block-git-in-mounted-projects):

   ```sh
   infisical agent-vault run --session-token <session-token> --proxy <proxy-host>:17323 -- \
     git clone https://github.com/OWNER/REPO.git /home/agent/REPO
   ```

It passes if:

- a test branch can be pushed through the proxy
- a push to a repository outside the token's scope fails
- `curl https://github.com` fails without the proxy
- a host that is not approved returns `403` through the proxy
- pushing stops working after you revoke the session (allow about a minute)

To undo it, revoke the session, delete the GitHub token, and run `pnpm hermes:sandbox:firewall hermes`.

## Still to find out

- Which proxy address a sandbox can use in OrbStack without opening the port to the LAN
- How to give Hermes' SSH commands the proxy settings every time, since `terminal.ssh_passthrough_env` is off
- Whether the Cursor provider works through the proxy

## Alternative

Hermes has a similar built-in proxy, [iron-proxy](https://hermesagent.com/docs/user-guide/egress/iron-proxy). It supports only the `docker` terminal backend, not our SSH sandboxes.
