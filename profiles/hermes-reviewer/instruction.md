# Add the hermes-reviewer Profile

`hermes-reviewer` checks the work of `hermes-engineer` before it is reported as done. It runs in the `hermes` container, shares the `hermes-sandbox` VM with `default` and `hermes-engineer`, and has no Slack bot.

Run the commands on your Mac from the repository root. The `hermes` container must be running.

## Files

| File | Goes to |
| --- | --- |
| `SOUL.md` | `~/Projects/AI/.hermes/profiles/hermes-reviewer/SOUL.md` |
| `instruction.md` | Stays here |

Nothing else needs copying. Hermes creates the profile's config, keys and bundled skills, including `sdlc-review`, which it loads for reviews. Do not copy another profile's `config.yaml` or `.env` over them, because they hold the sandbox settings.

## Steps

### 1. Create the profile, locked

```sh
pnpm hermes:profile:create hermes -p hermes-reviewer
```

It gets the model and provider keys of `default`, but its commands fail until step 4. Ignore the `Next: pnpm hermes:sandbox:create` line, which is for a profile with its own VM.

### 2. Describe it

```sh
docker exec hermes hermes profile describe hermes-reviewer \
  --text "Independently reviews hermes-engineer's work in jh-ai and approves it or sends it back"
```

### 3. Copy its role

Agents can edit this repo, so read `SOUL.md` before you copy it:

```sh
cp profiles/hermes-reviewer/SOUL.md ~/Projects/AI/.hermes/profiles/hermes-reviewer/SOUL.md
```

### 4. Connect it to the shared sandbox

This restarts the `hermes` container, so wait until no card is running:

```sh
pnpm hermes:sandbox:switch hermes -p hermes-reviewer --shared
pnpm hermes:sandbox:verify hermes -p hermes-reviewer --shared
```

Keep `--shared` in both. `verify` should end by saying that Hermes is configured to use `hermes-sandbox`. Stop here if it does not.

### 5. Check the profile

```sh
docker exec hermes hermes -p hermes-reviewer skills list | grep sdlc-review
docker exec -it -u hermes hermes hermes -p hermes-reviewer
```

The first command should print the skill. In the chat that the second one opens, ask it to run:

```sh
hostname; whoami; ls /opt/data/.env; ls -d /workspace/jh-ai
```

Expect `hermes-sandbox`, `agent`, `No such file or directory`, and `/workspace/jh-ai`.

### 6. Let it take cards

See which profiles may take cards:

```sh
docker exec hermes hermes config get kanban.dispatch_profiles
```

If it is not set, every profile can take cards, so skip this. If it prints a list, set it again with `hermes-reviewer` added. The command replaces the whole list, so keep any other names:

```sh
docker exec hermes hermes config set kanban.dispatch_profiles "default,hermes-engineer,hermes-reviewer"
docker exec hermes hermes kanban diagnostics
```

### 7. Update the engineer's role

The engineer's original role tells it to finish every card without a review. `profiles/hermes-engineer/SOUL.md` changes that. Compare it with the live file:

```sh
diff ~/Projects/AI/.hermes/profiles/hermes-engineer/SOUL.md profiles/hermes-engineer/SOUL.md
```

Expect four changed lines: where to find the Hermes source, `git status`, where its shell runs, and how it finishes a card. If anything else differs, correct the copy in this repo first. Then copy it:

```sh
cp profiles/hermes-engineer/SOUL.md ~/Projects/AI/.hermes/profiles/hermes-engineer/SOUL.md
```

### 8. Try it

Ask `default` in Slack:

```text
hermes-reviewer is set up. Send one small test card through hermes-engineer and hermes-reviewer.
```

In the card's history, check that `hermes-reviewer` made the final decision:

```sh
docker exec -u hermes hermes hermes kanban show CARD_ID
```

[Engineer](../../docs/Hermes%20Agent/Engineer.md#review) describes how reviews work.

## Optional: use a different model

A different model from the engineer's may notice different mistakes:

```sh
docker exec -it -u hermes hermes hermes -p hermes-reviewer model
```

## Change its role later

Edit `SOUL.md` here, review the diff, then repeat step 3. New cards use the new text.

## Remove it

This permanently deletes the profile's config, memory and sessions. Tell `default` first, so new cards stop naming it as reviewer. If you set a list in step 6, set it again without `hermes-reviewer`.

```sh
docker exec -it hermes hermes profile delete hermes-reviewer
```

Do not run `pnpm hermes:sandbox:delete` for it. The VM is shared.
