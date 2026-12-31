const { randomBytes } = require('node:crypto');

/** Message box shown under the attachment list. */
function composerHtml() {
  const nonce = randomBytes(16).toString('base64');
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}';">
<style nonce="${nonce}">
  body { padding: 8px 12px; color: var(--vscode-foreground); font: var(--vscode-font-size) var(--vscode-font-family); }
  textarea { box-sizing: border-box; width: 100%; min-height: 96px; resize: vertical; padding: 6px; font: inherit;
    color: var(--vscode-input-foreground); background: var(--vscode-input-background);
    border: 1px solid var(--vscode-input-border, var(--vscode-widget-border, transparent)); }
  textarea:focus { outline: 1px solid var(--vscode-focusBorder); outline-offset: -1px; }
  button { width: 100%; margin-top: 8px; padding: 6px; border: 0; font: inherit; cursor: pointer;
    color: var(--vscode-button-foreground); background: var(--vscode-button-background); }
  button:hover { background: var(--vscode-button-hoverBackground); }
  button:focus-visible { outline: 1px solid var(--vscode-focusBorder); outline-offset: 2px; }
  button:disabled { opacity: 0.5; cursor: default; }
  p { margin: 8px 0 0; color: var(--vscode-descriptionForeground); }
  [hidden] { display: none; }
</style>
</head>
<body>
  <button id="setToken" hidden>Set Slack token</button>
  <button id="setThread" hidden>Set Slack thread</button>
  <div id="form" hidden>
    <textarea id="text" aria-label="Message to Hermes" placeholder="Message Hermes"></textarea>
    <button id="send">Send</button>
    <p id="target"></p>
  </div>
<script nonce="${nonce}">
  const vscode = acquireVsCodeApi();
  const $ = (id) => document.getElementById(id);
  let state = { attachments: 0, sending: false };
  $('text').value = vscode.getState()?.text ?? '';

  function render() {
    const ready = state.hasToken && state.thread;
    $('setToken').hidden = state.hasToken !== false;
    $('setThread').hidden = !state.hasToken || Boolean(state.thread);
    $('form').hidden = !ready;
    $('text').disabled = state.sending;
    $('send').disabled = state.sending || (!$('text').value.trim() && !state.attachments);
    $('send').textContent = state.sending ? 'Sending…'
      : state.attachments ? 'Send with ' + state.attachments + (state.attachments === 1 ? ' file' : ' files') : 'Send';
    if (ready) $('target').textContent = 'Posts as you to thread ' + state.thread.threadTs + ' in ' + state.thread.channel;
  }
  function send() {
    if (!$('send').disabled) vscode.postMessage({ type: 'send', text: $('text').value });
  }

  $('text').addEventListener('input', () => { vscode.setState({ text: $('text').value }); render(); });
  $('text').addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); send(); }
  });
  $('send').addEventListener('click', send);
  for (const id of ['setToken', 'setThread']) $(id).addEventListener('click', () => vscode.postMessage({ type: id }));
  window.addEventListener('message', ({ data }) => {
    if (data.type === 'state') state = data;
    if (data.type === 'sent') { $('text').value = ''; vscode.setState({ text: '' }); }
    render();
  });
  vscode.postMessage({ type: 'ready' });
</script>
</body>
</html>`;
}

module.exports = { composerHtml };
