# Back Up and Version a Hermes Agent

There are two commands, for two different jobs:

| | Full backup | Git export |
| --- | --- | --- |
| Command | `pnpm hermes:backup` | `pnpm hermes:profile:export` |
| Use it for | Recovering after a lost or damaged Mac or data directory | Seeing what changed in an agent's configuration, and going back |
| Contains | Almost everything, including keys and chat history | Config, `SOUL.md`, skills, scripts, plugins, and job definitions |
| Secrets | Yes, so the file is encrypted | None that the script can detect |
| Covers | The whole agent with all its profiles | One profile |

The Git export is not a backup. It has no keys, memories, or chat history. Never put a full backup in Git, even encrypted.

Run the commands on your Mac from the repository root. The agent's container must be running. Pass `hermes` for the original install or an isolated agent's name, such as `modulo`.

Official references:

- [Profiles](https://hermesagent.com/docs/user-guide/profiles)
- [age](https://github.com/FiloSottile/age)
- [gitleaks](https://github.com/gitleaks/gitleaks)

## Contents

- [Full backup](#full-backup)
  - [1. Set up encryption](#1-set-up-encryption)
  - [2. Make a backup](#2-make-a-backup)
  - [3. Store it off the Mac](#3-store-it-off-the-mac)
  - [4. Test a restore](#4-test-a-restore)
  - [Restore for real](#restore-for-real)
  - [What a backup contains](#what-a-backup-contains)
- [Refused folders](#refused-folders)
- [Git export](#git-export)
  - [1. Create a private repo](#1-create-a-private-repo)
  - [2. Block secrets at commit](#2-block-secrets-at-commit)
  - [3. Export a profile](#3-export-a-profile)
  - [4. Review and commit](#4-review-and-commit)
  - [Restore from Git](#restore-from-git)
  - [What an export contains](#what-an-export-contains)
- [Troubleshooting](#troubleshooting)

## Full backup

### 1. Set up encryption

Backups are encrypted with `age`:

```sh
brew install age
```

Then choose one:

- **Passphrase:** nothing to set up. Each backup asks for one. Leave it empty and `age` generates a strong one and prints it.
- **Key pair:** no prompt when backing up. Only the secret key can open the backups.

To use a key pair:

```sh
mkdir -p ~/.config/age
age-keygen -o ~/hermes-backup-key.txt
age-keygen -y ~/hermes-backup-key.txt > ~/.config/age/hermes-backup.pub
```

Save the contents of `~/hermes-backup-key.txt` in your password manager, check the saved copy, then delete the file. Add the public key to `~/.zshrc`:

```sh
export HERMES_BACKUP_AGE_RECIPIENT="$(cat ~/.config/age/hermes-backup.pub)"
```

Without the key or passphrase, a backup cannot be opened.

### 2. Make a backup

```sh
pnpm hermes:backup modulo
```

This runs:

```sh
docker exec -u hermes hermes-modulo hermes backup -o /tmp/hermes-backup.XXXXXXXX/backup.zip
docker exec -u hermes hermes-modulo cat /tmp/hermes-backup.XXXXXXXX/backup.zip |
  age -r "$HERMES_BACKUP_AGE_RECIPIENT" > ~/Backups/hermes/modulo-<date>-<time>.zip.age
docker exec -u hermes hermes-modulo rm -rf /tmp/hermes-backup.XXXXXXXX
```

The agent can keep working. The unencrypted zip exists only in the container's temp folder and is removed when the script ends, including after an error or Ctrl-C. If the container stops or the script is force-killed partway, the zip can stay there. When the script cannot remove it, it prints the command to run.

If Hermes could not read every file, the script shows why and saves nothing.

To save somewhere else, add a folder:

```sh
pnpm hermes:backup modulo /Volumes/Backup/hermes
```

The script refuses this repo and any [folder that an agent can see](#refused-folders). It never deletes old backups.

Add `--routines-paused` only when the backup will start a second copy of the agent. Every scheduled job in it is then paused.

There is no `-p` option. `hermes -p <profile> backup` also backs up the whole agent, not just that profile.

### 3. Store it off the Mac

A backup on the same Mac does not survive losing the Mac. Copy the `.zip.age` file to an external drive or cloud storage. Keep the key or passphrase in your password manager, not next to the backups.

### 4. Test a restore

Do this once now, and again after changing how you encrypt. It restores into a spare agent: an empty data directory that no service uses.

Two running copies must never use the same bot tokens, or they compete for the same messages. This test has no network and never starts the gateway. The import also switches messaging off and pauses the jobs in the copy.

Decrypt the backup. With a key pair, first save the key from your password manager to `~/hermes-backup-key.txt` again. With a passphrase, leave out `-i` and the key file:

```sh
mkdir -m 700 ~/hermes-restore ~/Projects/AI/.hermes-restore-test
age -d -i ~/hermes-backup-key.txt -o ~/hermes-restore/backup.zip ~/Backups/hermes/<file>.zip.age
```

Restore it:

```sh
docker run --rm -it --network none \
  -e HERMES_UID="$(id -u)" -e HERMES_GID="$(id -g)" \
  -v ~/Projects/AI/.hermes-restore-test:/opt/data \
  -v ~/hermes-restore:/restore:ro \
  nousresearch/hermes-agent:latest \
  import --force --keep-host --messaging-off --routines-paused /restore/backup.zip
```

`--messaging-off` and `--routines-paused` need `--keep-host`, which leaves out some of the main profile's settings, including its model and Web UI login. That is fine for a test, but do not use it for a real restore.

Look inside. Replace the last line with `cron list --all`, then `profile list`:

```sh
docker run --rm -it --network none \
  -e HERMES_UID="$(id -u)" -e HERMES_GID="$(id -g)" \
  -v ~/Projects/AI/.hermes-restore-test:/opt/data \
  nousresearch/hermes-agent:latest \
  sessions list
```

Expect your recent sessions, your jobs marked `[paused]`, and your profiles.

Both folders now hold your keys in plain text. Delete them, along with the key file if you put it back on the Mac:

```sh
rm -rf ~/hermes-restore ~/Projects/AI/.hermes-restore-test
```

> **Warning:** Never try out `hermes import --keep-host` inside a running agent's container, even with another `HERMES_HOME`. It can pause that container's live gateway.

### Restore for real

This example replaces `modulo`. Stop the old copy first, including one on another machine, and set its data aside:

```sh
pnpm hermes:agent:stop modulo
mv ~/Projects/AI/.hermes-modulo ~/Projects/AI/.hermes-modulo-old
mkdir -m 700 ~/Projects/AI/.hermes-modulo ~/hermes-restore
age -d -i ~/hermes-backup-key.txt -o ~/hermes-restore/backup.zip ~/Backups/hermes/<file>.zip.age
```

Restore and start it:

```sh
export HERMES_UID="$(id -u)" HERMES_GID="$(id -g)"
docker compose -f docker/hermes/docker-compose.yml run --rm \
  -v ~/hermes-restore:/restore:ro modulo import --force /restore/backup.zip
pnpm hermes:agent:start modulo
pnpm hermes:agent:doctor modulo
```

For the original install, use the service `hermes` and the folder `~/Projects/AI/.hermes`. If the backup was made with `--routines-paused`, resume each job with `pnpm hermes:agent:cli modulo cron resume <id>`.

When the agent works, delete `~/hermes-restore` and the old data.

### What a backup contains

| Included | Left out |
| --- | --- |
| `config.yaml`, `SOUL.md`, skills, scripts, plugins | Hermes itself, downloaded models, and installed tools |
| `.env`, `auth.json`, and other saved logins | Browser profiles that Hermes manages, so website logins are lost |
| `state.db`, sessions, memories, Kanban boards, and logs | Most caches, `node_modules`, and Python environments |
| Jobs and their history | Older backups and snapshots |
| Every profile in `profiles/` | `.git` folders and symlinks |

It covers only the agent's data directory. These need their own backup:

- project folders, such as `~/Projects/AI-modulo-canton-app`
- files in the agent's [sandbox VM](Installation.md#optional-run-commands-in-a-sandbox-vm)
- this repo, which holds the Compose file

## Refused folders

Both commands refuse to save in this repo, in a folder that `docker/hermes/docker-compose.yml` mounts, or anywhere inside those. Symlinks are followed.

The check reads the Compose file, not the VMs. It misses mounts you added in OrbStack yourself, and mounts you removed from the file but not from the VM. An ordinary VM without `isolated: true` sees all your Mac's files, including your backups.

## Git export

### 1. Create a private repo

Use a separate repo that holds only exports, and keep it private. The files can still contain personal details such as names, channel IDs, and job prompts.

```sh
mkdir ~/Projects/hermes-config
git -C ~/Projects/hermes-config init
```

One repo can hold every agent. Do not mount it into an agent's container or a VM. The script refuses `jh-ai` and any [folder that an agent can see](#refused-folders).

### 2. Block secrets at commit

The export script checks for secrets, but no check finds everything. Add gitleaks as a second one:

```sh
brew install gitleaks
cat > ~/Projects/hermes-config/.git/hooks/pre-commit <<'EOF'
#!/bin/sh
exec gitleaks git --pre-commit --staged --redact --verbose
EOF
chmod +x ~/Projects/hermes-config/.git/hooks/pre-commit
```

Hooks are not part of a clone, so repeat this on another Mac.

Some plugins include tests with made-up keys, which gitleaks may report. Look at each finding. If it is not a real secret, add its fingerprint to `.gitleaksignore` in the top folder of the repo.

### 3. Export a profile

```sh
pnpm hermes:profile:export modulo ~/Projects/hermes-config
```

For a profile inside an agent:

```sh
pnpm hermes:profile:export hermes ~/Projects/hermes-config -p hermes-engineer
```

This runs:

```sh
docker exec -i -u hermes hermes /opt/hermes/.venv/bin/python3 -I - \
  build /opt/data hermes-engineer < scripts/hermes-profile-export.py > export.tar
tar -xf export.tar -C new
python3 scripts/hermes-profile-export.py check new
git -C ~/Projects/hermes-config add -A -f -- hermes/hermes-engineer
```

Each profile gets its own folder, `<agent>/<profile>`. The main profile is `default`, so the first example writes to `modulo/default`. The script:

- replaces and stages only that folder, and never commits or pushes
- stops if that folder has changes you have not staged
- changes nothing if it finds a secret or anything else fails

Keep your own notes outside those folders.

### 4. Review and commit

Read the whole first diff before committing. After that, each diff shows only what changed.

```sh
git -C ~/Projects/hermes-config diff --cached
git -C ~/Projects/hermes-config commit -m "Update modulo"
```

If a secret was committed, replace it at the provider. Deleting it in a later commit leaves it in the history.

### Restore from Git

To undo one setting, look it up in the history and change it with `pnpm hermes:agent:cli modulo config set`.

To rebuild an agent when there is no full backup:

1. Create it and add its provider keys. Follow the [empty directory steps](Docker.md#alternative-start-from-an-empty-directory).
2. Stop it and copy the files in. For a profile of the original install, the target is `~/Projects/AI/.hermes/profiles/<name>/`.

   ```sh
   pnpm hermes:agent:stop modulo
   rsync -a --exclude /cron/ ~/Projects/hermes-config/modulo/default/ ~/Projects/AI/.hermes-modulo/
   ```

3. Add the remaining keys to `~/Projects/AI/.hermes-modulo/.env`, such as the [Slack tokens](Slack%20Setup.md).
4. Start it, then set a new Web UI password:

   ```sh
   pnpm hermes:agent:start modulo
   pnpm hermes:agent:webapp modulo
   ```

   To keep the old login instead, put its values in `.env` before starting, and skip the second command. Keep the single quotes, because the hash contains `$`:

   ```sh
   HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH='<password_hash>'
   HERMES_DASHBOARD_BASIC_AUTH_SECRET='<secret>'
   ```

5. Recreate each job from `cron/jobs.json`. Do not copy that file in, because it is missing what Hermes needs to run the jobs. For example:

   ```sh
   pnpm hermes:agent:cli modulo cron create "0 10 * * *" "<prompt>" --name "<name>" --deliver "<deliver>"
   ```

### What an export contains

| Included | Changed or left out |
| --- | --- |
| `config.yaml`, with comments | `password_hash` and `secret` under `dashboard.basic_auth` are removed |
| `SOUL.md`, `skills/`, `scripts/`, `plugins/` | Lock files, usage records, databases, logs, caches, links, and credential files such as `.env` and `*.pem` |
| `cron/jobs.json` | Only the job definitions. Run times, status, repeat limits, and custom model URLs are removed |

Everything else is left out, including sessions, memories, `state.db`, and `.env`. The script lists any links and credential files it skipped.

It stops if it finds:

- a value in `config.yaml` or a job that looks like a secret
- a secret from the agent's `.env` or `auth.json` in any exported file
- a common key format, such as a Slack or GitHub token, in any exported file

It does not use `hermes profile export`. That command keeps sessions and memories, leaves the Web UI login in `config.yaml`, and replaces code that looks like a secret with `***`, which breaks plugins.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| `age is required` | Run `brew install age`. |
| `Container ... is not running` | Run `pnpm hermes:agent:start <agent>`. |
| `Hermes could not make a complete backup` | The lines above it name the files. Fix them or try again. If another backup is running, wait for it. |
| `an unencrypted backup may still be in ...` | Start the container if needed, then run the command shown. |
| `Export stopped: secrets found` | Move each listed value to the agent's `.env`. In `config.yaml`, refer to it as `${NAME}`. |
| `has changes that this export would replace` | Run `git status` in the export repo. Stage, commit, or discard the listed files. |
