# Run Hermes on Unraid

This guide moves the `hermes` agent from your Mac to an Unraid server. The Hermes container stays almost the same. OrbStack runs only on macOS, so the sandbox becomes an Unraid VM that Hermes reaches over SSH.

> **Not tested on Unraid yet.** This guide is based on the setup in this repo and the official docs. Keep the Mac install until [step 7](#7-verify) passes.

| | Mac | Unraid |
| --- | --- | --- |
| Hermes | Docker in OrbStack | Docker on Unraid |
| Sandbox | OrbStack isolated machine, shares a kernel with the containers | KVM virtual machine with its own kernel |
| Sandbox address | `hermes-sandbox.orb.local` | Reserved LAN IP |
| Hermes data | `~/Projects/AI/.hermes` | `/mnt/cache/appdata/hermes` |
| Project | `~/Projects/jh-ai` | `/mnt/cache/projects/jh-ai` |
| Commands | `pnpm hermes:*` | `docker compose` |

Official references:

- [Unraid VM preparation](https://docs.unraid.net/unraid-os/using-unraid-to/create-virtual-machines/overview-and-system-prep/)
- [Unraid VM setup](https://docs.unraid.net/unraid-os/using-unraid-to/create-virtual-machines/vm-setup/)
- [Compose Manager Plus](https://github.com/mstrhakr/compose_plugin)
- [Hermes SSH backend](https://hermesagent.com/docs/user-guide/configuration#ssh-backend)

## Contents

- [Before you start](#before-you-start)
- [1. Prepare Unraid](#1-prepare-unraid)
- [2. Copy the project](#2-copy-the-project)
- [3. Create the sandbox VM](#3-create-the-sandbox-vm)
- [4. Set up Compose](#4-set-up-compose)
- [5. Move the Hermes data](#5-move-the-hermes-data)
- [6. Connect Hermes to the VM](#6-connect-hermes-to-the-vm)
- [7. Verify](#7-verify)
- [8. Clean up](#8-clean-up)
- [Go back to the Mac](#go-back-to-the-mac)
- [Web UI](#web-ui)
- [Everyday commands](#everyday-commands)
- [What does not carry over](#what-does-not-carry-over)
- [Move another agent](#move-another-agent)
- [Troubleshooting](#troubleshooting)

## Before you start

- **Never run both copies at once.** They use the same Slack tokens and would compete for messages.
- **CPU:** the server needs Intel VT-x or AMD-V, turned on in the BIOS. **Info** in the Unraid web UI shows it as HVM.
- **Memory:** the container may use up to 4 GB. Add what you give the VM, for example another 4 GB.
- **Network:** use wired Ethernet. Unraid does not recommend bridged VMs over Wi-Fi.

Replace these example values throughout:

| Value | Meaning |
| --- | --- |
| `tower.local` | Your Unraid server |
| `/mnt/cache` | Your SSD pool, if it has another name |
| `192.168.1.50` | The VM's IP address |
| `1100` | User and group ID that owns the files in the container, the VM, and on Unraid |

## 1. Prepare Unraid

1. In **Apps**, install **Compose Manager Plus**. This guide uses it only for the `docker compose` command.
2. In **Settings → Network Settings**, turn on **Enable bridging**. This creates `br0`. You may need to stop Docker and VMs first.
3. In **Settings → VM Manager**, enable VMs.
4. Turn on SSH in **Settings → Management Access**. Set up an SSH key for `root`, because step 5 pipes data over SSH.
5. Keep the `appdata`, `projects`, and `domains` shares on the SSD pool only, with no secondary storage. Otherwise the mover can move files that are in use.

Use `/mnt/cache/...` paths, not `/mnt/user/...`. Hermes keeps SQLite databases in its data directory, and the direct path avoids Unraid's user share layer.

In the Unraid terminal, create the folders:

```sh
install -d -o 1100 -g 1100 -m 700 /mnt/cache/appdata/hermes /mnt/cache/appdata/hermes-restore
install -d -m 700 /mnt/cache/appdata/hermes-compose
install -d -o 1100 -g 1100 /mnt/cache/projects/jh-ai
```

Do not share `appdata` over SMB. It holds the API keys.

## 2. Copy the project

On your Mac:

```sh
rsync -a --exclude node_modules ~/Projects/jh-ai/ root@tower.local:/mnt/cache/projects/jh-ai/
ssh root@tower.local chown -R 1100:1100 /mnt/cache/projects/jh-ai
```

This is now a separate copy. Edits on your Mac no longer reach the agent until you sync them, for example through Git.

## 3. Create the sandbox VM

### Create the VM

1. Download the Ubuntu Server ISO for `amd64` to the `isos` share.
2. In **VMs**, add a Linux or Ubuntu VM with these settings:

    | Setting | Value |
    | --- | --- |
    | Name | `hermes-sandbox` |
    | Autostart | On |
    | CPU and memory | For example 2 cores and 4 GB |
    | vDisk | For example 64 GB, on the SSD pool |
    | Network source | `br0` |
    | Unraid Share Mode | VirtioFS |
    | Unraid source path | `/mnt/cache/projects/jh-ai` |
    | Unraid mount tag | `jh-ai` |

3. Install Ubuntu over VNC. Create your own admin user, not `agent`. Do not reuse a password from another system.
4. Reserve the VM's IP address in your router.

Share only the project folder. Never share `appdata`, because the agent could then read the keys.

### Add the user and the mount

On your Mac, print the sandbox's public key:

```sh
docker exec -u hermes hermes cat /opt/data/sandbox_key.pub
```

In the VM's VNC console, open a root shell with `sudo -i`. Replace the key below, then run:

```sh
apt-get update
apt-get install -y openssh-server nftables qemu-guest-agent git curl

useradd -m -u 1100 -s /bin/bash agent
install -d -o agent -g agent -m 700 /home/agent/.ssh
echo 'ssh-ed25519 AAAA...' > /home/agent/.ssh/authorized_keys
chown agent:agent /home/agent/.ssh/authorized_keys
chmod 600 /home/agent/.ssh/authorized_keys
chmod 700 /home/agent
echo 'PasswordAuthentication no' > /etc/ssh/sshd_config.d/00-hermes.conf

mkdir -p /workspace/jh-ai
echo 'jh-ai /workspace/jh-ai virtiofs defaults,nofail 0 0' >> /etc/fstab
systemctl daemon-reload
mount /workspace/jh-ai
runuser -u agent -- sh -c 'touch /workspace/jh-ai/.sandbox-test && rm /workspace/jh-ai/.sandbox-test && echo writable'
```

The last line must print `writable`. Do not give `agent` sudo. Password login over SSH is now off for every user, so use the VNC console for admin work.

To type less in VNC, run the block over SSH as your admin user before password login is turned off.

### Add the firewall

These are the rules the OrbStack sandbox uses. They allow replies to Hermes, DNS, DHCP, and the IPv4 internet. They block new connections to Unraid and the rest of your local network, and all IPv6 traffic. In the same root shell:

```sh
cat > /etc/hermes-sandbox.nft <<'RULES'
table inet hermes_sandbox
delete table inet hermes_sandbox
table inet hermes_sandbox {
  chain output {
    type filter hook output priority 0; policy accept;
    oifname "lo" accept
    ct state established,related accept
    udp dport { 53, 67 } accept
    tcp dport 53 accept
    icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
    meta nfproto ipv6 reject
    ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3 } reject
  }
}
RULES
nft -c -f /etc/hermes-sandbox.nft

cat > /etc/systemd/system/hermes-sandbox-firewall.service <<'UNIT'
[Unit]
Description=Block sandbox access to Unraid and local networks
DefaultDependencies=no
Wants=network-pre.target
Before=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/hermes-sandbox.nft

[Install]
WantedBy=sysinit.target
UNIT

mkdir -p /etc/systemd/system/ssh.service.d
cat > /etc/systemd/system/ssh.service.d/hermes-firewall.conf <<'DROPIN'
[Unit]
Requires=hermes-sandbox-firewall.service
After=hermes-sandbox-firewall.service
DROPIN

systemctl daemon-reload
systemctl enable hermes-sandbox-firewall ssh
reboot
```

After the restart, check it from the VNC console. Use your Unraid server's IP address and web UI port:

```sh
findmnt /workspace/jh-ai
timeout 5 bash -c '</dev/tcp/github.com/443' && echo 'internet ok'
timeout 5 bash -c '</dev/tcp/192.168.1.10/80' && echo 'NOT BLOCKED' || echo 'LAN blocked'
```

Expect the mount, `internet ok`, and `LAN blocked`. Root in the VM can change these rules. For a stronger block, put the VM on its own VLAN and restrict it in your router.

## 4. Set up Compose

Keep the live Compose files outside the project. The agent can write to the project, and whoever controls the Compose file can control Unraid.

Review the Compose file on your Mac with `git diff docker/hermes/`, then copy it:

```sh
scp docker/hermes/docker-compose.yml root@tower.local:/mnt/cache/appdata/hermes-compose/
```

On Unraid, create `/mnt/cache/appdata/hermes-compose/docker-compose.unraid.yml`. It replaces the Mac project path:

```yaml
services:
  hermes:
    volumes:
      - type: bind
        source: /mnt/cache/projects/jh-ai
        target: /workspace/jh-ai
        bind:
          create_host_path: false
```

Create `/mnt/cache/appdata/hermes-compose/.env`:

```sh
COMPOSE_FILE=docker-compose.yml:docker-compose.unraid.yml
HERMES_DATA_DIR=/mnt/cache/appdata/hermes
HERMES_UID=1100
HERMES_GID=1100
```

Check the result and pull the image:

```sh
cd /mnt/cache/appdata/hermes-compose
docker compose config hermes
docker compose pull hermes
```

The output must show both `/mnt/cache` paths, and no `/root/Projects` path.

**Always name the service**, as in `docker compose up -d hermes`. Without a name, Compose also tries to start the other agents, whose projects are not on Unraid. For the same reason, do not use **Compose Up** or autostart in the plugin. The container has `restart: unless-stopped`, so Docker starts it again after a reboot.

## 5. Move the Hermes data

Use a backup instead of copying the folder. It copies the databases safely and leaves out Python environments and `node_modules`, which may not run on another CPU type. See [Backup](../Hermes%20Agent/Backup.md#full-backup) for the encryption setup.

On your Mac, back up and then stop the agent. Anything it does after the backup is not moved:

```sh
pnpm hermes:backup hermes
pnpm hermes:stop
```

Decrypt the backup straight to Unraid. With a passphrase, leave out `-i` and the key file:

```sh
age -d -i ~/hermes-backup-key.txt ~/Backups/hermes/<file>.zip.age |
  ssh root@tower.local 'umask 077; cat > /mnt/cache/appdata/hermes-restore/backup.zip'
```

On Unraid, restore it:

```sh
cd /mnt/cache/appdata/hermes-compose
chown 1100:1100 /mnt/cache/appdata/hermes-restore/backup.zip
docker compose run --rm \
  -v /mnt/cache/appdata/hermes-restore:/restore:ro \
  hermes import --force /restore/backup.zip
```

## 6. Connect Hermes to the VM

The restored config still points at `hermes-sandbox.orb.local`. Change it before starting the gateway:

```sh
docker compose run --rm hermes config set TERMINAL_SSH_HOST 192.168.1.50
docker compose run --rm hermes -p hermes-engineer config get TERMINAL_SSH_HOST
```

If the second command prints `hermes-sandbox.orb.local`, `hermes-engineer` shares this sandbox:

```sh
docker compose run --rm hermes -p hermes-engineer config set TERMINAL_SSH_HOST 192.168.1.50
```

If it prints another name, that profile has its own sandbox. Create a second VM for it and use that address. Check any other profiles the same way.

Start Hermes and test SSH:

```sh
docker compose up -d hermes
docker exec -u hermes hermes chmod 600 /opt/data/sandbox_key
docker exec -u hermes hermes ssh -i /opt/data/sandbox_key \
  -o StrictHostKeyChecking=accept-new agent@192.168.1.50 'hostname; whoami'
```

Expect `hermes-sandbox` and `agent`. The other SSH settings, such as `terminal.ssh_sync_files false`, come with the backup.

### Optional: copy the sandbox home

The backup does not include files the agent keeps in `/home/agent`. On your Mac:

```sh
orb -m hermes-sandbox -u root tar -C /home/agent \
  --exclude=./.ssh --exclude=./.cache --exclude=./.local -czf - . |
  ssh root@tower.local 'umask 077; cat > /mnt/cache/appdata/hermes-restore/home.tgz'
```

On Unraid:

```sh
docker exec -i -u hermes hermes ssh -i /opt/data/sandbox_key agent@192.168.1.50 \
  'tar -xzf - -C /home/agent' < /mnt/cache/appdata/hermes-restore/home.tgz
```

Install command-line tools again instead of copying them. Programs built for an Apple Silicon Mac do not run on an Intel or AMD server.

## 7. Verify

On Unraid:

```sh
docker exec hermes hermes doctor
docker exec hermes hermes config get terminal.backend
docker exec hermes hermes cron list
docker logs --tail 50 hermes
```

`terminal.backend` must be `ssh`. Then start a new Slack thread and ask Hermes to run:

```sh
hostname; whoami; ls /opt/data/.env; ls /workspace/jh-ai
```

Expect `hermes-sandbox`, `agent`, `No such file or directory`, and the project files. Also run one scheduled job, and restart Unraid once to check that the VM and the container come back.

## 8. Clean up

The restore folder holds your keys in plain text. On Unraid:

```sh
rm -rf /mnt/cache/appdata/hermes-restore
```

Keep the Mac copy stopped until you trust the new one. Do not run `pnpm hermes:start` on the Mac.

## Go back to the Mac

Stop Hermes on Unraid first:

```sh
cd /mnt/cache/appdata/hermes-compose
docker compose stop hermes
```

Then run `pnpm hermes:start` on your Mac. It continues from where it stopped, without anything that happened on Unraid.

## Web UI

The ports stay bound to `127.0.0.1` on Unraid, so they are not open to your network. From your Mac, open a tunnel:

```sh
ssh -L 9120:127.0.0.1:9120 root@tower.local
```

Then open `http://localhost:9120`. Stop the tunnel before you use the Web UI of a Hermes on your Mac.

## Everyday commands

Run these in `/mnt/cache/appdata/hermes-compose`:

| Task | Command |
| --- | --- |
| Start | `docker compose up -d hermes` |
| Stop | `docker compose stop hermes` |
| Restart | `docker compose restart hermes` |
| Logs | `docker logs --tail 50 hermes` |
| Upgrade | `docker compose pull hermes && docker compose up -d hermes` |
| Any Hermes command | `docker exec -it hermes hermes <command>` |

Back up before an upgrade. To make an encrypted backup from your Mac:

```sh
ssh root@tower.local 'docker exec -u hermes hermes hermes backup -o /tmp/backup.zip >&2 &&
  docker exec -u hermes hermes cat /tmp/backup.zip' |
  age -r "$HERMES_BACKUP_AGE_RECIPIENT" > ~/Backups/hermes/unraid-$(date +%Y%m%d-%H%M%S).zip.age
ssh root@tower.local docker exec -u hermes hermes rm -f /tmp/backup.zip
```

Read the output. If Hermes reports an error, do not rely on that file. Back up the VM and `/mnt/cache/projects` separately.

## What does not carry over

- **`pnpm hermes:sandbox:*`** calls `orb` and uses `.orb.local` addresses. Manage the VM in the Unraid web UI instead.
- **The other `pnpm hermes:*` scripts** use the Mac's paths and local Docker. Run from the Mac, they still act on the Mac's copy.
- **VM files in `vms/`** apply only to OrbStack.
- **The [`.git` block](../Hermes%20Agent/Installation.md#block-git-in-mounted-projects)** is not ported. The agent can change `.git` in the shared project, and hooks there run as whoever uses Git. Do not run Git in that folder as `root` on Unraid, or over SMB from your Mac. Move changes through a remote repository, and review them before running anything.

## Move another agent

Move one agent at a time, each with its own VM, data directory, and project:

1. Create its project folder and its data folder. `HERMES_DATA_DIR` is a prefix, so `modulo` uses `/mnt/cache/appdata/hermes-modulo`.
2. Create a VM such as `hermes-sandbox-modulo`, with that agent's own public key.
3. Add the service to `docker-compose.unraid.yml` with its project path.
4. Repeat steps 5 to 8 with its service and container names. On the Mac, use `pnpm hermes:backup modulo` and `pnpm hermes:agent:stop modulo`.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| `bind source path does not exist` | The project folder is missing, or you left out the service name. See [step 4](#4-set-up-compose). |
| SSH to the VM times out | Check that the VM is running on `br0` and that its IP has not changed. |
| VM works from your Mac but not from the container | Make sure **Enable bridging** is on. With it off, Unraid may not be able to reach its own VMs. |
| SSH is refused after a restart | The firewall may have failed, which keeps SSH off. In the VNC console, run `systemctl status hermes-sandbox-firewall ssh`. |
| `Permission denied (publickey)` | Check that `authorized_keys` matches `/opt/data/sandbox_key.pub`. |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Expected if you rebuilt the VM. Run `docker exec -u hermes hermes ssh-keygen -R 192.168.1.50`, then test again. Otherwise find out why first. |
| `/workspace/jh-ai` is empty in the VM | Run `mount /workspace/jh-ai` as root. Check that the mount tag is `jh-ai` and the mode is VirtioFS. |
| Permission denied in the project or data folder | The owner must be `1100:1100`. Check with `ls -ln`. |
| Slack messages are answered twice or not at all | Make sure the Mac copy is stopped. |
