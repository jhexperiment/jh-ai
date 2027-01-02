# Isolate a Hermes Agent in Its Own Docker Container

This guide creates a new Hermes profile and runs it in a separate container. A profile on its own only separates Hermes state such as config, memory, and sessions. The separate container and data directory are what isolate it.

Run the `pnpm hermes:agent:*` commands from the repository root and pass the agent name after each one, except `pnpm hermes:agent:list`, which takes no name. Each agent is a service in `docker/hermes/docker-compose.yml`, and the scripts read its container name, data directory, and ports from that file. The examples use `modulo`, which is already defined there.

For an agent named `modulo`, the scripts use:

- Compose service: `modulo`
- Container: `hermes-modulo`
- Network: `hermes_modulo`
- Data directory: `~/Projects/AI/.hermes-modulo`
- Source profile: `~/Projects/AI/.hermes/profiles/modulo`

Official references:

- [Profiles](https://hermesagent.com/docs/user-guide/profiles)
- [Docker setup](https://hermesagent.com/docs/user-guide/docker#when-you-do-want-a-separate-container)

## Contents

- [0. Define the service](#0-define-the-service)
- [1. Create the profile](#1-create-the-profile)
- [2. Move it to its own directory](#2-move-it-to-its-own-directory)
- [3. Start the isolated container](#3-start-the-isolated-container)
- [4. Restore what the profile borrowed from the original install](#4-restore-what-the-profile-borrowed-from-the-original-install)
- [Optional: Add another provider](#optional-add-another-provider)
  - [Switch to the new provider](#switch-to-the-new-provider)
  - [Use it as a fallback](#use-it-as-a-fallback)
  - [Remove a provider](#remove-a-provider)
- [Optional: Web UI](#optional-web-ui)
- [Optional: OpenAI-compatible API](#optional-openai-compatible-api)
- [Optional: Slack](#optional-slack)
- [5. Remove the original copy](#5-remove-the-original-copy)
- [Managing the new container](#managing-the-new-container)
- [Deleting a profile](#deleting-a-profile)
- [Alternative: start from an empty directory](#alternative-start-from-an-empty-directory)
- [pnpm script reference](#pnpm-script-reference)

## 0. Define the service

To add another agent, add a service and a matching network to `docker/hermes/docker-compose.yml` with unused host ports:

```yaml
services:
  personal:
    <<: *hermes
    container_name: ${HERMES_CONTAINER:-hermes}-personal
    ports:
      - "127.0.0.1:8646:8642"
      - "127.0.0.1:9124:9120"
    volumes:
      - ${HERMES_DATA_DIR:-${HOME}/Projects/AI/.hermes}-personal:/opt/data
    networks: [personal]

networks:
  personal:
```

The service name must match the agent name you pass to the scripts. The scripts refuse a service that shares a container name, data directory, or network with another service.

## 1. Create the profile

Create the profile inside the running `hermes` container:

```sh
pnpm hermes:agent:create modulo
```

This runs:

```sh
docker exec -it hermes hermes profile create modulo --isolated-auth --no-alias
```

This puts the new profile in `~/Projects/AI/.hermes/profiles/modulo`. It inherits the current model and `CURSOR_API_KEY`, and leaves out the Slack tokens. `--isolated-auth` gives it its own copy of `auth.json`, which it needs once it leaves the shared directory.

Pass other `hermes profile create` options after the name:

```sh
pnpm hermes:agent:create modulo --clone
pnpm hermes:agent:create modulo --no-credentials
```

- `--clone` also copies the config, `SOUL.md`, skills, memories, and plugins.
- `--no-credentials` starts with no keys or model, for fully separate credentials. The script drops `--isolated-auth` when you use it.

## 2. Move it to its own directory

```sh
pnpm hermes:agent:move modulo
```

This stops the original container so the profile's database is not being written during the copy, then starts it again. It refuses to overwrite an existing `~/Projects/AI/.hermes-modulo`.

This runs:

```sh
docker stop hermes

mkdir -m 700 ~/Projects/AI/.hermes-modulo
rsync -a \
  --exclude '/gateway.lock' --exclude '/gateway.pid' --exclude '/gateway.sock' \
  --exclude '/gateway_state.json' --exclude '/runtime/' --exclude '/cache/' \
  ~/Projects/AI/.hermes/profiles/modulo/ ~/Projects/AI/.hermes-modulo/
chmod 700 ~/Projects/AI/.hermes-modulo

docker start hermes
```

In the new container, this profile becomes that install's `default` profile. Copy the files directly. `hermes profile export` strips credentials, and `hermes profile import` cannot replace `default`.

## 3. Start the isolated container

```sh
pnpm hermes:agent:start modulo
```

This runs:

```sh
export HERMES_UID="$(id -u)"
export HERMES_GID="$(id -g)"
docker compose -f docker/hermes/docker-compose.yml up -d modulo
```

The `modulo` service mounts only `~/Projects/AI/.hermes-modulo` and publishes `8643` for the API and `9121` for the Web UI on `127.0.0.1`. Sharing `~/Projects/AI/.hermes` would remove the isolation and can corrupt Hermes data. Its dedicated network keeps it apart from the `hermes` container.

Change ports in the service definition. To change resource limits for one agent, override `deploy.resources.limits` in that service.

The `modulo` service also mounts `~/Projects/AI-modulo-canton-app` read-write at `/workspace/AI-modulo-canton-app`. Its `HERMES_WRITE_SAFE_ROOT` includes that path so the file tools can edit the project. To start the agent's work there:

```sh
pnpm hermes:agent:cli modulo config set terminal.cwd /workspace/AI-modulo-canton-app
pnpm hermes:agent:restart modulo
```

## 4. Restore what the profile borrowed from the original install

A profile created without `--clone` relies on the `cursor-provider` plugin in the main install. Install it in the new container:

```sh
pnpm hermes:agent:cursor:plugin modulo
```

This runs:

```sh
docker exec -it hermes-modulo hermes plugins install cursor-provider
docker compose -f docker/hermes/docker-compose.yml restart modulo
docker exec hermes-modulo hermes doctor
```

If you used `--no-credentials`, also add a key and choose a model:

```sh
pnpm hermes:agent:cursor:auth modulo
pnpm hermes:agent:model modulo
```

This runs:

```sh
docker exec -it hermes-modulo hermes auth add cursor
docker exec -it hermes-modulo hermes model
```

If you used `--clone`, check these copied settings:

- The `hermes-docs` MCP server points to `/opt/data/hermes-docs-mcp/`. Copy that folder with `pnpm hermes:agent:docs:copy modulo`, or remove the MCP entry with `pnpm hermes:agent:docs:remove modulo`.
- The dashboard login and session secret match the original install. Set a new password with `pnpm hermes:agent:webapp modulo`.

## Optional: Add another provider

An agent can hold credentials for several providers at once. Credentials added here stay in this agent's data directory, so other agents do not get them. This example adds Anthropic next to Cursor:

```sh
pnpm hermes:agent:cli modulo auth add anthropic --type api-key
pnpm hermes:agent:cli modulo auth list
```

This runs:

```sh
docker exec -it hermes-modulo hermes auth add anthropic --type api-key
docker exec -it hermes-modulo hermes auth list
```

The first command prompts for the key, which keeps it out of your shell history. It does not change the agent's default model. For another provider, replace `anthropic` with its ID, such as `openrouter`. The [provider docs](https://hermesagent.com/docs/integrations/providers) list the IDs and which providers support a subscription login instead of a key.

### Switch to the new provider

To change the default provider and model, use the model wizard, then start a new chat session:

```sh
pnpm hermes:agent:model modulo
```

The wizard can also set up a provider you have not added yet, including a custom OpenAI-compatible endpoint. For a model server running on your Mac, use `host.docker.internal` instead of `localhost` in the URL, for example `http://host.docker.internal:11434/v1` for Ollama.

Inside a chat, `/model` switches between providers that are already set up. The change applies to that session unless you add `--global`.

### Use it as a fallback

To keep the current default and use the new provider only when the default fails, for example on a rate limit or an outage:

```sh
pnpm hermes:agent:fallback:add modulo
pnpm hermes:agent:fallback:check modulo
pnpm hermes:agent:restart modulo
```

This runs:

```sh
docker exec -it hermes-modulo hermes fallback add
docker exec -it hermes-modulo hermes fallback check
docker compose -f docker/hermes/docker-compose.yml restart modulo
```

See [Fallback Models](Fallback%20Models.md) for other profiles, removing fallbacks, and when Hermes switches.

### Remove a provider

If the provider is the current default or a fallback, choose another default or run `pnpm hermes:agent:fallback:remove modulo` first. Then remove its credential by the number shown in `auth list`:

```sh
pnpm hermes:agent:cli modulo auth remove anthropic 1
```

## Optional: Web UI

```sh
pnpm hermes:agent:webapp modulo
```

This runs:

```sh
docker exec hermes-modulo hermes config set webapp.enabled true
docker exec hermes-modulo hermes config set webapp.host 0.0.0.0
docker exec hermes-modulo hermes config set webapp.port 9120
docker exec hermes-modulo hermes config set webapp.public_url "http://localhost:9121"
docker exec -it hermes-modulo hermes webapp password --username admin
docker compose -f docker/hermes/docker-compose.yml restart modulo
```

The script reads the host port from the Compose service. Override the username with `HERMES_WEBAPP_USER`. Then open `http://localhost:9121` and sign in.

## Optional: OpenAI-compatible API

Port `8643` on the host forwards to the container's API server, which stays off until you enable it.

```sh
pnpm hermes:agent:api modulo
```

This writes the following lines to `~/Projects/AI/.hermes-modulo/.env`, restarts the container, and prints the generated key:

```sh
API_SERVER_ENABLED=true
API_SERVER_HOST=0.0.0.0
API_SERVER_KEY=<new key>
```

To reuse a key, set `API_SERVER_KEY` before running the script.

## Optional: Slack

Each agent needs its own Slack app. See [Slack Setup](Slack%20Setup.md).

## 5. Remove the original copy

Once the new container works, delete the leftover profile from the first one:

```sh
pnpm hermes:agent:delete-profile modulo
```

This runs:

```sh
docker exec -it hermes hermes profile delete modulo
```

See [Deleting a profile](#deleting-a-profile) for what to check first and what is removed.

## Managing the new container

Use the `pnpm hermes:agent:*` scripts for the new container. The original `pnpm hermes:*` scripts target only the `hermes` service.

The `pnpm hermes:agent:*` scripts also accept `hermes` for the original install, for example `pnpm hermes:agent:restart hermes`. The exceptions are `create`, `move`, `delete-profile`, and `docs:copy`, which only apply to isolated agents.

To run any other Hermes command in the new container, pass it after the agent name:

```sh
pnpm hermes:agent:cli modulo mcp list
```

To back up an agent, or keep its configuration in Git, see [Backup](Backup.md).

## Deleting a profile

Deleting a profile permanently removes its directory in the original install, `~/Projects/AI/.hermes/profiles/<name>`. That includes its config, `.env`, memories, sessions, and skills. Hermes also stops the profile's gateway and removes its shell alias. The `default` profile cannot be deleted this way.

The command runs only in the `hermes` container. It does not restart that container, and it does not touch the isolated agent's container or its data in `~/Projects/AI/.hermes-<name>`.

### If the profile was moved to its own container

Check that the new agent works first. The delete script only checks that its data directory exists.

```sh
pnpm hermes:agent:list
pnpm hermes:agent:doctor modulo
```

Anything the original profile did after the move exists only in the original copy. Then delete it:

```sh
pnpm hermes:agent:delete-profile modulo
```

Type the profile name when asked to confirm.

### If the profile was never moved

The `pnpm` script refuses a name that has no service in `docker/hermes/docker-compose.yml`. Run the command directly instead. This deletes the only copy unless you have made another one:

```sh
docker exec -it hermes hermes profile delete <name>
```

### Confirm it is gone

```sh
docker exec hermes hermes profile list
```

If the delete reports that session identity cleanup is still pending, restart the original install and finish the cleanup:

```sh
pnpm hermes:restart
docker exec hermes hermes profile purge-identity <name>
```

## Alternative: start from an empty directory

If the new agent does not need to inherit anything from the current install, skip steps 1, 2, and 5. Create an empty data directory and run setup against it:

```sh
pnpm hermes:agent:setup modulo
```

This runs:

```sh
mkdir -m 700 ~/Projects/AI/.hermes-modulo
export HERMES_UID="$(id -u)"
export HERMES_GID="$(id -g)"
docker compose -f docker/hermes/docker-compose.yml run --rm modulo setup
```

Then start the container as in step 3. To use Cursor models, install `cursor-provider` and add a key as in step 4.

## pnpm script reference

| Script | What it does |
| --- | --- |
| `pnpm hermes:agent:list` | List all agents, including the original `hermes`, with their state, ports, and data directory |
| `pnpm hermes:agent:create <name> [options]` | Create the profile in the original `hermes` container |
| `pnpm hermes:agent:move <name>` | Copy the profile into its own data directory |
| `pnpm hermes:agent:setup <name>` | Run interactive setup against the agent's data directory |
| `pnpm hermes:agent:start <name>` | Start the agent's Compose service |
| `pnpm hermes:agent:upgrade <name>` | Pull the image and recreate the agent's Compose service |
| `pnpm hermes:agent:stop <name>` | Stop the agent container |
| `pnpm hermes:agent:restart <name>` | Restart the agent container |
| `pnpm hermes:agent:rm <name>` | Remove the agent container, keeping its data |
| `pnpm hermes:agent:ps <name>` | Show the agent container |
| `pnpm hermes:agent:logs <name>` | Show the last 50 log lines |
| `pnpm hermes:agent:status <name>` | `hermes status --full` |
| `pnpm hermes:agent:doctor <name>` | `hermes doctor` |
| `pnpm hermes:agent:cli <name> [args]` | Run any Hermes command in the agent container |
| `pnpm hermes:agent:cursor:plugin <name>` | Install `cursor-provider`, restart, and run `hermes doctor` |
| `pnpm hermes:agent:cursor:auth <name>` | `hermes auth add cursor` |
| `pnpm hermes:agent:model <name>` | `hermes model` |
| `pnpm hermes:agent:fallback:add <name> [-p profile]` | Add a [fallback model](Fallback%20Models.md) |
| `pnpm hermes:agent:fallback:list <name> [-p profile]` | Show the fallback list |
| `pnpm hermes:agent:fallback:check <name> [-p profile] [--live]` | Check that each fallback is usable |
| `pnpm hermes:agent:fallback:remove <name> [-p profile]` | Pick a fallback to remove |
| `pnpm hermes:agent:fallback:clear <name> [-p profile]` | Remove all fallbacks, after asking |
| `pnpm hermes:agent:skills <name> [-p profile]` | Choose which skills are on or off. See [Disable Skills](Disable%20Skills.md) |
| `pnpm hermes:agent:docs:copy <name>` | Copy `hermes-docs-mcp` from the original install |
| `pnpm hermes:agent:docs:remove <name>` | Remove the `hermes-docs` MCP entry |
| `pnpm hermes:agent:webapp <name>` | Enable the Web UI, set its password, and restart |
| `pnpm hermes:agent:api <name>` | Enable the API server with a new key and restart |
| `pnpm hermes:agent:slack:manifest <name>` | Write the Slack app manifest with the bot named "Hermes". To use another name, see [Slack Setup](Slack%20Setup.md#isolated-agent) |
| `pnpm hermes:agent:delete-profile <name>` | Delete the leftover profile from the original install |
| `pnpm hermes:backup <name> [folder]` | Save an encrypted [full backup](Backup.md#full-backup) of the agent |
| `pnpm hermes:profile:export <name> <repo> [-p profile]` | Stage a profile's configuration, without secrets, in a [Git repo](Backup.md#git-export) |
