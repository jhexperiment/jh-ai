# Hermes Engineering Notes

Findings about how Hermes, Slack, and the IDEs actually behave. The `default` and `hermes-engineer` agents both read this before Hermes engineering work and add to it afterward. See [Engineer](Engineer.md) for how they work together.

Each entry gives the finding, how it was checked, and the date. Correct an entry when it turns out to be wrong. Setup steps belong in the other guides here, and secrets do not belong anywhere in this repo.

## Backup and export

Setup steps are in [Backup](Backup.md). All entries here are for Hermes v1.1.2.

### `hermes backup` always covers the whole install

`hermes -p <profile> backup` backs up the root data directory with every profile, not just the named one. The zip is not encrypted and includes `.env` and `auth.json`. If a file cannot be read, Hermes keeps the incomplete zip and exits with 1.

- **Checked:** `run_backup` in `hermes_cli/backup.py`, and backups of a made-up data directory with and without `-p`, 2026-12-31.

### `hermes profile export` is not safe or usable for Git

- It leaves `dashboard.basic_auth.password_hash` and `secret` in `config.yaml`.
- It includes sessions and memories. For a named profile it also includes `state.db` and logs. For `default` it leaves those two out.
- It replaces anything that looks like a secret with `***`, including code. `self.api_key=api_key` becomes `self.api_key=***`, which is not valid Python. This changed 75 files in the skills and plugins of `default`.

`scripts/hermes-profile-export.py` reads the profile directly for these reasons.

- **Checked:** real exports of `default` and `hermes-engineer` compared with their source files, 2026-12-31.

### `hermes import --keep-host` can pause the live gateway

`--messaging-off` and `--routines-paused` only work together with `--keep-host`. That option finds the gateway to pause by profile name, not by data directory. Run in a live container with `HERMES_HOME` set to a scratch folder, it still acts on the real `gateway-default`.

- **Do instead:** test imports in a separate container, or in a scratch home shaped like `<dir>/profiles/<unused name>`, which has no gateway.
- **Checked:** `gateway_paused` in `hermes_cli/backup_keep_host/policy.py`, 2026-12-31. A test import with a scratch home reached the live gateway. The gateway did not accept the pause, so the import was refused and the gateway kept running. With the unused profile name the import worked, with Slack off and the job paused.

### Ctrl-C does not stop a command started with `docker exec`

Without `-t`, Ctrl-C ends `docker exec` on the Mac, but the command keeps running in the container. A script has to stop it and clean up its files. `scripts/hermes-backup.sh` saves the process ID for this.

- **Checked:** general Docker behavior, simulated with a stand-in for `docker` on 2026-12-31. Not tested with real Docker.

## Profiles and sandboxes

### A new profile can inherit the sandbox of `default`

`hermes profile create` without `--clone` copies `TERMINAL_ENV` and the `TERMINAL_SSH_*` settings from the `.env` of `default`. If `default` is sandboxed, the new profile's commands go to that same sandbox, even though `config get terminal.backend` prints `local`.

- **Do instead:** create it with `pnpm hermes:profile:create`. See [Create a locked profile](Installation.md#create-a-locked-profile).
- **Checked:** ran the v1.1.2 source with a throwaway data directory, 2027-01-01.

### A failed SSH backend does not fall back to a local shell

With `terminal.backend ssh` and a host that does not resolve, `terminal`, `read_file`, `write_file`, `search_files`, and `execute_code` all return an SSH error.

- **Checked:** called each tool under such a profile in the v1.1.2 source, with a `local` profile as the control, 2027-01-01. Not run in the real container.

### Infisical Agent Vault does not carry Slack Socket Mode

Its proxy does not support WebSockets or clients that only speak HTTP/2. Infisical's guide for the Hermes gateway also suggests `terminal.backend local`, which would undo our sandboxes. See [Agent Vault](Agent%20Vault.md).

- **Checked:** Infisical's docs, 2027-01-01. Not run.

## MCP servers

### Limiting the tools of an MCP server

Setup steps for Git are in [Git Access](Git%20Access.md).

- `hermes mcp test` lists every tool the server offers and ignores `tools.include`. `hermes mcp list` shows how many are selected.
- Answering `Y` in `hermes mcp add` enables every tool. To avoid that, set `tools.include` with `hermes config set` before `command`. It accepts a JSON list.
- `tools.include` does not cover `list_resources` and `read_resource`. Turn them off with `tools.resources false`.
- `mcp-server-git` 2026.12.25 does not run commit hooks in `git_commit`.
- **Checked:** the v1.1.2 source with a throwaway data directory and a scratch repository, 2027-01-01. Not run in the real container.

## OrbStack VM files

Setup steps are in [VM files](Installation.md#vm-files).

### `cloud-init status --wait` has three results

It exits with 0 for success, 1 for failure, and 2 when cloud-init finished with recoverable errors (since cloud-init 23.4). A disabled cloud-init is not a failure by exit code alone. `scripts/vm-config.sh` stops on 1 and on `disabled`, and prints a warning on 2.

- **Checked:** the [CLI reference](https://docs.cloud-init.io/en/latest/reference/cli.html) and [return codes](https://docs.cloud-init.io/en/latest/explanation/return_codes.html) for 26.2.1, 2027-01-01. The handling of `disabled` is a precaution and was tested only with a stand-in for `orb`.

### Sandbox mounts come only from Compose

VM files set limits and packages, not mounts. J H tried `machine.mounts` in `vms/*.yml` and dropped it on 2027-01-01, so do not add it back unless he asks.

- **OrbStack syntax:** `--mount SOURCE[:DEST]`, repeated, or `orb config set machine.<vm>.mounts` with a comma-separated list, then a restart. The docs describe mounts only for isolated machines. They give no read-only option and no command to remove every mount.
- **Checked:** [Isolated machines](https://docs.orbstack.dev/machines/isolated), with release notes up to v2.3.2, 2027-01-01. Not run.

### Do not mount anything under `/home/agent`

The mount would create `/home/agent` as root before `hermes:sandbox:user` runs `useradd -m`, which does not take over an existing home folder. `agent` could then not open its own home. No script checks for this, so do not add such a mount in Compose.

- **Checked:** reasoned from `scripts/hermes-sandbox.sh` and how `useradd` works, 2027-01-01. Not reproduced.

### File tools can write only to `/opt/data` unless Compose says otherwise

The Hermes image sets `HERMES_WRITE_SAFE_ROOT=/opt/data`. A service that does not override it gets `Write denied` in its sandbox, even in `/home/agent`. `hermes:sandbox:switch` only extends the variable when the service already sets it, and otherwise prints a warning with the line to add. `3d-printing` was the only service without it, until 2027-01-01.

- **Checked:** the [v1.1.2 Dockerfile](https://github.com/NousResearch/hermes-agent/blob/v1.1.2/Dockerfile), 2027-01-01. Not checked in the running `hermes-3d-printing` container.

### Backup and audit checks read Compose, not the VMs

`hermes:backup`, `hermes:profile:export` and `hermes:audit` refuse to save in this repo or in folders that Compose mounts. They do not ask OrbStack, so they miss a mount that was added by hand, or one that was removed from Compose but is still in the VM. They also do not cover ordinary VMs without `isolated: true`, which see all the Mac's files.

All three use the check in `scripts/hermes-private.sh`.

- **Checked:** `scripts/hermes-backup.sh` and `scripts/hermes-audit.sh` with stand-ins for `docker`, `age` and `git`, 2027-01-01. Not run on the Mac.

### A mount over `.git` holds, until `.git` is replaced

Setup steps are in [Block .git in mounted projects](Installation.md#block-git-in-mounted-projects). On a project mounted from the Mac:

- The mount ignores case, so `.GIT` opens the same folder. The cover applies to that name too.
- In a user namespace of its own, a user without `sudo` cannot unmount the cover, and a bind mount of the project does not reveal what is under it.
- Renaming the covered folder fails where the cover is mounted. From a mount namespace without the cover, the rename works. The cover then moves with the old folder, and a new `.git` is exposed. Processes from before the block can be in such a namespace, so restart the sandbox after installing it.
- **Checked:** a scratch folder in `/workspace/jh-ai` from `hermes-sandbox`, with `unshare -Urm`, kernel 7.3.7-orbstack, 2027-01-01. The real `.git` was not used. A rename made on the Mac itself was not tested.

### A failed service that SSH requires also takes down `ssh.socket`

With `Requires=` on `ssh.service` only, `ssh.socket` still listens after a failed start. The first connection is reset, then the socket fails with `trigger-limit-hit` and later connections are refused. SSH does not recover by itself. The retries can also use up the start limit of the required service, so run `systemctl reset-failed` on all three before starting SSH again.

Stopping a required service stops `ssh.service` too. Remove the requirement and run `systemctl daemon-reload` first.

- **Checked:** stand-in units with the same dependencies in the user manager of `hermes-sandbox`, systemd 259, 2027-01-01. Not run with the real SSH units.

### The agent's own jobs can start before SSH

In `hermes-sandbox`, `cron` runs and `agent` has lingering on, so its user services start at boot without a login. A protection ordered only before `ssh.service` can come too late. The `.git` block runs before `sysinit.target` for this reason.

- **Checked:** `systemctl is-active cron` and `loginctl show-user agent -p Linger` in `hermes-sandbox`, 2027-01-01.

### Which parts of the `.git` block have run in a real sandbox

- **First version (top-level `.git` only):** J H installed it in `hermes-sandbox`, and it survived a real restart. From inside as `agent`: the service is active and enabled, `ssh.service` requires it, `.git` is a read-only, mode-000 tmpfs, and SSH works. Not seen: the output of `git:check`, and whether `unblock` works.
- **Second version (submodules, and `hermes:sandbox:restart`):** not run in a real sandbox yet. It was tested with real mounts on the Mac mount and on tmpfs, in a private namespace, with stand-ins for `orb`, `docker` and `systemctl`. This included an upgrade from the first version.

Update this entry once the second version has run.

- **Checked:** 2026-12-31 (HST) by `default` for the first version, 2027-01-01 for the second.

### Covering the `.git` file of a submodule

`packages/openclaw/.git` is a file (`gitdir: ../../.git/modules/packages/openclaw`), so its data is already under the cover of the top-level `.git`. The file itself matters because `git status` in the parent project also runs Git in submodules, and would use a planted repository.

- A tmpfs cannot cover a file. A bind mount of an empty, mode-000 file can. Writing to it, deleting it or renaming over it then fails.
- That is not enough: renaming a folder above it still works. Each folder from the project down to the submodule must be mounted on itself, and then those renames fail too.
- Across such a mount, a move becomes a copy and a hard link fails.
- To read a file under its cover, bind its folder in a new mount namespace (`unshare -m`). A plain bind does not include the mounts inside.
- A process that was already working in the folder is outside the new mounts and can still write to the file. `check` reads under the cover for this reason.
- **Checked:** scratch folders on the Mac mount and `scripts/hermes-sandbox.sh` with `unshare -Urm`, util-linux 2.41.3, 2027-01-01. Not tested: how the covers react when a submodule is changed on the Mac while the sandbox runs.

### Test mounts with shared propagation

Mounts in the real sandbox are `shared`, but `unshare -m` makes them private, which hides problems. With shared mounts, a folder mounted on itself joins the same peer group, so each level doubles the number of mounts below it. `mount --make-private` followed by `--make-shared` gives the new mount its own group and stops this.

- **Do instead:** run `mount --make-rshared /` first inside the test namespace. It also still contains the live covers, so give test mounts a different source name.
- **Checked:** `/proc/self/mountinfo` in `hermes-sandbox` and in a test namespace, kernel 7.3.7-orbstack, 2027-01-01.

### `find -mindepth` also turns off `-prune`

`find DIR -mindepth 2 -name .git -prune` still searches `DIR/.git`, because tests and actions are skipped above that depth. Leave `-mindepth` out and drop the unwanted result afterward.

- **Checked:** findutils 4.10.0, 2027-01-01.

### The VM file scripts have not run with real `yq` or `orb`

The tests used stand-ins for `yq`, `orb` and `docker`. Still to confirm on the Mac: the merge with yq v4, and `orb create -c` together with `--isolated` and `--mount`. Update this entry once they have been tried.

- **Checked:** 2027-01-01.

## Kanban runs

### An unattended run cannot run downloaded programs or inline Python

A card's run has nobody to approve flagged commands. Running a file it just downloaded, `python3 -c`, and `execute_code` were all refused. Running a script file from `/home/agent` with `sh` worked. File tools also refuse paths outside `HERMES_WRITE_SAFE_ROOT`, including `/tmp`. If a test needs a tool such as `yq`, install it in the sandbox before the card starts. `git` was also missing from `hermes-sandbox`.

Shell heredocs, recursive deletes and `find -exec rm` are refused too. Create files with `write_file`, and delete test files by name with `rm` and `rmdir`. Scratch data on a tmpfs in a private namespace needs no cleanup.

- **Checked:** refusals during a card in `hermes-sandbox`, 2027-01-01. Hermes version not checked during that run.

### `kanban.dispatch_profiles` limits which profiles get cards

Cards for unlisted profiles are skipped and stay in `ready`. A key that is present but empty allows no profiles. Only removing the key allows all of them.

- **Checked:** `hermes kanban dispatch --dry-run` with and without the key in the v1.1.2 source, 2027-01-01.

### An unattended run cannot edit a file named `Agents.md`

Hermes v1.1.2 asks for approval before writing to instruction files such as `AGENTS.md`, `CLAUDE.md`, and `SOUL.md`. It ignores case, so a guide named `Agents.md` counts as one. A Kanban run has nobody to approve the write, so it is refused. Our [Docker](Docker.md) guide had that name until 2026-12-31. Avoid these names for ordinary docs.

- **Checked:** `tools/builtin/files/guards.py` and a refused edit during a card, 2026-12-31.

## Skills

Setup steps are in [Disable Skills](Disable%20Skills.md).

### How the disabled skill lists behave

- `hermes-agent` cannot be disabled. The picker drops it from the list when saving, and Hermes ignores it in `config.yaml`.
- A skill is off on a platform if it is in `skills.disabled` or in that platform's list. Saving a platform in the picker copies the global list into the platform's list, so turning a skill on globally later can leave it off there.
- `hermes skills config` exits with 0 even when nothing changed.
- `hermes skills opt-out --remove` can delete `hermes-agent`, but the next skill sync adds it back, even while opted out.
- **Checked:** read in the source of the v1.1.2 tag on GitHub (`hermes_cli/skills_config.py`, `agent/skill_utils.py`, `tools/skills_sync.py`, `tools/skills_sync_bundled_ops.py`), 2026-12-31. Not run.

## Slack

### Messages posted with a user token are dropped

Slack adds the posting app's `bot_id` to messages sent with a user token (`xoxp-`). Hermes v1.1.2 treats any message with a `bot_id` as a bot message, even when the author is listed in `platforms.slack.extra.api_human_users`. That list only helps when the message has no `bot_id`. By default (`allow_bots: none`) the message is dropped. `allow_bots: mentions` lets it past this check only if it @mentions the bot, and `all` always does, but both also let real bots through.

- **Workaround:** the `slack-ide-posts` plugin in `packages/grok-build/hermes-slack-extension/hermes-plugin`. Remove it once Hermes fixes the issue.
- **Checked:** v1.1.2 `plugins/platforms/slack/adapter.py` (`_event_declares_bot_sender`, `_drop_bot_sender`) and a test against the real adapter with a simulated Slack connection, 2026-12-31. The `bot_id` behavior comes from [hermes-agent#173325](https://github.com/NousResearch/hermes-agent/issues/173325) and has not been checked in our workspace.

### Attachments

Hermes v1.1.2 accepts any file type and saves every accepted file to disk for the agent to open.

- **Size limit:** 20 MB for documents, meaning anything that is not an image, audio or video. Images, audio and video are limited only by `gateway.max_inbound_media_bytes` (128 MB by default). Setting that below 20 MB, other than `0` (no limit), lowers the document limit too. Empty documents are skipped.
- **Text in the message:** the contents of UTF-8 text files up to 100 KB (102,400 bytes) also go directly in the message. Hermes must recognize the file as text, by its extension (`_TEXT_INJECT_EXTENSIONS`) or a `text/*` type from Slack. Forwarded files, files shared from another member, and files sent with a slash command are not inlined.
- **Checked:** `_slack_attachment_limit`, `_cache_slack_file`, `_cache_slack_document` and `_collect_inbound_media` in the same file, 2026-12-31. The size, type and encoding rules were run against the real adapter methods with simulated downloads. The forwarded, shared and slash command exceptions were only read in the source.

## IDEs

### Files cannot be dragged from the editor into Slack

VS Code does not hand Explorer files to other desktop apps. Editors built on it, such as Cursor and Grok Build Desktop, are expected to behave the same way.

- **Checked:** [vscode#329709](https://github.com/microsoft/vscode/issues/329709), 2026-12-31. Not tested in Cursor or Grok Build Desktop.

### Dropping Explorer files onto an extension

Use a native tree view as the drop target. Dropping onto a webview needs Shift and stopped working in some VS Code releases.

- **Checked:** tree view drops tested in VS Code's web version with the Hermes Slack extension, 2026-12-31. Webview problem reported in [vscode#339278](https://github.com/microsoft/vscode/issues/339278).

### Chatting with Hermes in the editor over ACP

`hermes acp` works, including reading a linked file from this repo. The Mac and the container use different paths, so the test translated `~/Projects/jh-ai` to `/workspace/jh-ai` in both directions.

The two VS Code extensions checked have gaps:

- **ACP Client** 0.2.0 lists Hermes, but its README says file attachments do not work yet.
- **VSCode ACP** has no Hermes entry. It rejects dropped text files unless the agent advertises `embeddedContext`, which Hermes v1.1.2 does not.

- **Checked:** a scripted ACP session with Hermes v1.1.2 and the source of both extensions, 2026-12-31. Neither extension was run with Hermes.
