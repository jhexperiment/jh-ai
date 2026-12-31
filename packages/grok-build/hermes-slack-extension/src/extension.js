const vscode = require('vscode');
const { Attachments } = require('./attachments');
const { composerHtml } = require('./composer');
const { SlackClient, parseThreadLink } = require('./slack');

const TOKEN_KEY = 'slackUserToken';
const THREAD_KEY = 'slackThread';
// For local tests only. It is an environment variable, not a setting, so a repo cannot redirect the token.
const API_URL = process.env.HERMES_SLACK_API_URL;

/** @param {vscode.ExtensionContext} context */
function activate(context) {
  const attachments = new Attachments();
  const log = vscode.window.createOutputChannel('Hermes Slack');
  /** @type {vscode.WebviewView | undefined} */
  let composer;
  let sending = false;

  /** @returns {{channel: string, threadTs: string, link: string} | undefined} */
  const getThread = () => context.globalState.get(THREAD_KEY);

  async function refresh() {
    composer?.webview.postMessage({
      type: 'state',
      hasToken: Boolean(await context.secrets.get(TOKEN_KEY)),
      thread: getThread(),
      attachments: attachments.items.length,
      sending,
    });
  }

  async function setToken() {
    const token = (
      await vscode.window.showInputBox({
        title: 'Slack user token',
        prompt: 'The User OAuth Token from your Hermes IDE Bridge Slack app. It is kept in the IDE secret storage.',
        placeHolder: 'xoxp-…',
        password: true,
        ignoreFocusOut: true,
        validateInput: (v) => (v.trim().startsWith('xoxp-') ? undefined : 'Enter a user token that starts with xoxp-'),
      })
    )?.trim();
    if (!token) return;
    const who = await new SlackClient(token, API_URL).call('auth.test');
    await context.secrets.store(TOKEN_KEY, token);
    vscode.window.showInformationMessage(`Connected to ${who.team} as ${who.user}.`);
  }

  async function setThread() {
    const link = await vscode.window.showInputBox({
      title: 'Hermes Slack thread',
      prompt: 'In Slack, open the ⋯ menu on any message in the thread and choose Copy link.',
      placeHolder: 'https://workspace.slack.com/archives/C…/p…',
      value: getThread()?.link,
      ignoreFocusOut: true,
      validateInput: (v) => (parseThreadLink(v) ? undefined : 'Paste a Slack message link'),
    });
    if (!link) return;
    await context.globalState.update(THREAD_KEY, parseThreadLink(link));
    await refresh();
  }

  function openThread() {
    const thread = getThread();
    return thread ? vscode.env.openExternal(vscode.Uri.parse(thread.link)) : setThread();
  }

  /** @param {string} text */
  async function send(text) {
    const token = await context.secrets.get(TOKEN_KEY);
    const thread = getThread();
    const items = [...attachments.items];
    if (sending || !token || !thread || (!text.trim() && !items.length)) return;
    sending = true;
    await refresh();
    try {
      const sensitive = attachments.sensitive(items);
      if (sensitive.length) {
        const answer = await vscode.window.showWarningMessage(
          `Post files that may contain secrets to Slack? ${sensitive.map((i) => i.source).join(', ')}`,
          { modal: true },
          'Post Anyway'
        );
        if (answer !== 'Post Anyway') return;
      }
      const result = await new SlackClient(token, API_URL).send(thread, text, await attachments.read(items));
      attachments.remove(items);
      composer?.webview.postMessage({ type: 'sent' });
      const { app_id, bot_id, client_msg_id } = result.message ?? {};
      log.appendLine(
        `${new Date().toISOString()} sent, ${items.length} file(s) ${JSON.stringify({ app_id, bot_id, client_msg_id })}`
      );
      vscode.window.setStatusBarMessage('$(check) Sent to Hermes in Slack', 4000);
    } finally {
      sending = false;
      await refresh();
    }
  }

  /** Show failures instead of leaving them in the developer console. */
  const guard =
    (fn) =>
    async (...args) => {
      try {
        return await fn(...args);
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        log.appendLine(`${new Date().toISOString()} error: ${message}`);
        vscode.window.showErrorMessage(`Hermes Slack: ${message}`);
      }
    };
  const command = (name, fn) => vscode.commands.registerCommand(`hermesSlack.${name}`, guard(fn));

  context.subscriptions.push(
    log,
    attachments.changed,
    attachments.onDidChangeTreeData(refresh),
    context.secrets.onDidChange(refresh),
    vscode.window.createTreeView('hermesSlack.attachments', {
      treeDataProvider: attachments,
      dragAndDropController: attachments,
    }),
    vscode.window.registerWebviewViewProvider('hermesSlack.composer', {
      resolveWebviewView(view) {
        composer = view;
        view.webview.options = { enableScripts: true, localResourceRoots: [] };
        view.webview.onDidReceiveMessage(
          guard((message) => {
            if (message.type === 'ready') return refresh();
            if (message.type === 'setToken') return setToken();
            if (message.type === 'setThread') return setThread();
            if (message.type === 'send') return send(String(message.text));
          })
        );
        view.onDidDispose(() => (composer = undefined));
        view.webview.html = composerHtml();
      },
    }),
    command('setToken', setToken),
    command('removeToken', () => context.secrets.delete(TOKEN_KEY)),
    command('setThread', setThread),
    command('openThread', openThread),
    command('addFiles', async (uri, uris) => {
      await attachments.addFiles(uris?.length ? uris : [uri]);
      await vscode.commands.executeCommand('hermesSlack.composer.focus');
    }),
    command('addSelection', async () => {
      const editor = vscode.window.activeTextEditor;
      if (!editor) return;
      attachments.addSelection(editor);
      await vscode.commands.executeCommand('hermesSlack.composer.focus');
    }),
    command('remove', (item) => attachments.remove([item])),
    command('clear', () => attachments.remove(attachments.items))
  );
}

module.exports = { activate };
