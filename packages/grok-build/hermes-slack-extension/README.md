# Hermes Slack extension

A panel for Grok Build Desktop, Cursor, and VS Code. Drop files or code selections into it, type a message, and it posts them as you in one Hermes Slack thread. Hermes replies in Slack.

## Set up

### 1. Create the Slack app

Use a separate app, not the Hermes bot's app. Hermes ignores messages posted by its own app.

1. Open <https://api.slack.com/apps>, choose **Create New App → From a manifest**, and paste `slack-app-manifest.json`.
2. Install it to your workspace.
3. Copy the **User OAuth Token** (`xoxp-…`) from **OAuth & Permissions**.

The token can post messages and upload files as you. It cannot read messages.

### 2. Let Hermes accept these messages

Slack marks messages posted through an app as bot messages, and Hermes v1.1.2 drops them. `hermes-plugin` makes Hermes accept them for the Slack member IDs you list. It is a workaround for [hermes-agent#173325](https://github.com/NousResearch/hermes-agent/issues/173325).

Run this from the repo root on the Mac, with your own member ID:

```sh
mkdir -p ~/Projects/AI/.hermes/plugins/slack-ide-posts
cp packages/grok-build/hermes-slack-extension/hermes-plugin/* ~/Projects/AI/.hermes/plugins/slack-ide-posts/
docker exec hermes hermes config set platforms.slack.extra.api_human_users '["U0AAAAAAA"]'
docker exec hermes hermes plugins enable slack-ide-posts --no-allow-tool-override
pnpm hermes:restart
```

Any app that holds a user token for a listed person can then message Hermes as that person.

### 3. Install the extension

```sh
cd packages/grok-build/hermes-slack-extension
npm run package
```

In the IDE, run **Extensions: Install from VSIX…** from the Command Palette and pick `hermes-slack.vsix`. Then:

1. Run **Hermes Slack: Focus on Attachments View**. The panel opens at the bottom, and you can drag its tab to a sidebar.
2. Click **Set Slack token** and paste the `xoxp-` token. It is kept in the IDE's secret storage.
3. Click **Set Slack thread** and paste a link from **⋯ → Copy link** on any message in the thread. Hermes must already be active in that thread.

## Use

- **Files:** drag them from the Explorer onto the Attachments list, or right-click and choose **Add to Hermes Slack Message**.
- **Code:** select it, right-click, and choose **Add Selection to Hermes Slack Message**.
- **Send:** press Cmd+Enter or click **Send**.

The message lists each file's path, so Hermes can open the original in its checkout. Files are read when you send, including unsaved edits. Selections keep the text from when you added them.

Limits: 10 attachments per message and 20 MB per file. Folders and empty files are not accepted. Files that often hold secrets, such as `.env` and `*.pem`, need confirmation.

## Troubleshooting

- **The message appears in Slack but Hermes does not answer:** check that `grep slack-ide-posts ~/Projects/AI/.hermes/logs/gateway.log` shows `installed for 1 user(s)`. Also check that Hermes has already replied in the thread.
- **Other errors:** see **Output → Hermes Slack**.

## Test

```sh
npm test
docker exec hermes /opt/hermes/.venv/bin/python /workspace/jh-ai/packages/grok-build/hermes-slack-extension/test/test_hermes_plugin.py
```

Run the second one after upgrading Hermes, because the plugin relies on internal Slack adapter methods.
