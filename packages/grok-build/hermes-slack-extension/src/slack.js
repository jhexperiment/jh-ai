// Slack Web API calls and message formatting. No VS Code imports, so tests can run in plain Node.

/** Slack's download cap for one document in the Hermes adapter. */
const MAX_FILE_BYTES = 20 * 1024 * 1024;
const MAX_FILES = 10;

const ERROR_HELP = {
  invalid_auth: 'The Slack token is not valid. Run "Hermes Slack: Set Slack User Token".',
  token_revoked: 'The Slack token was revoked. Run "Hermes Slack: Set Slack User Token".',
  missing_scope: 'The Slack app needs the chat:write and files:write user scopes. Add them and reinstall it.',
  channel_not_found: 'Slack cannot find that channel. Check the thread link and that you are a member.',
  not_in_channel: 'You are not a member of that Slack channel.',
  msg_too_long: 'The message is too long for Slack. Shorten it or attach the text as a file.',
  ratelimited: 'Slack is rate limiting requests. Wait a minute and send again.',
};

/**
 * Parse a link from Slack's "Copy link" into a thread target.
 * Links to a reply carry the parent in thread_ts, which is what Slack needs.
 * @param {string} link
 * @returns {{channel: string, threadTs: string, link: string} | undefined}
 */
function parseThreadLink(link) {
  let url;
  try {
    url = new URL(link.trim());
  } catch {
    return undefined;
  }
  if (url.protocol !== 'https:' || !url.hostname.endsWith('.slack.com')) return undefined;
  const match = /^\/archives\/([CDG][A-Z0-9]+)\/p(\d{10})(\d{6})\/?$/.exec(url.pathname);
  if (!match) return undefined;
  const parent = url.searchParams.get('thread_ts');
  if (parent !== null && !/^\d{10}\.\d{6}$/.test(parent)) return undefined;
  return { channel: match[1], threadTs: parent ?? `${match[2]}.${match[3]}`, link: url.href };
}

/** Escape Slack control characters, but keep user mentions such as <@U123> working. */
function escapeText(text) {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/&lt;@([UW][A-Z0-9]+)&gt;/g, '<@$1>');
}

/**
 * Message text plus the source of each attachment, so Hermes can find the original in its checkout.
 * @param {string} text
 * @param {string[]} sources
 */
function buildMessage(text, sources) {
  const parts = [];
  if (text.trim()) parts.push(escapeText(text.trim()));
  if (sources.length) {
    parts.push(['From the IDE:', ...sources.map((s) => `• \`${escapeText(s.replace(/`/g, "'"))}\``)].join('\n'));
  }
  return parts.join('\n\n');
}

class SlackClient {
  /** @param {string} token @param {string} [apiUrl] */
  constructor(token, apiUrl = 'https://slack.com/api') {
    this.token = token;
    this.apiUrl = apiUrl;
  }

  /** @param {string} method @param {Record<string, string>} params */
  async call(method, params = {}) {
    const response = await fetch(`${this.apiUrl}/${method}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${this.token}` },
      body: new URLSearchParams(params),
      signal: AbortSignal.timeout(60_000),
    });
    if (response.status === 429) throw new Error(ERROR_HELP.ratelimited);
    if (!response.ok) throw new Error(`Slack ${method} failed with HTTP ${response.status}.`);
    const data = /** @type {any} */ (await response.json());
    if (!data.ok) throw new Error(ERROR_HELP[data.error] ?? `Slack ${method} failed: ${data.error}`);
    return data;
  }

  /**
   * Post one threaded message. All files go into the same message, so Hermes gets a single turn.
   * @param {{channel: string, threadTs: string}} thread
   * @param {string} text
   * @param {{name: string, source: string, data: Uint8Array}[]} files
   */
  async send(thread, text, files) {
    const message = buildMessage(text, files.map((f) => f.source));
    if (!files.length) {
      return this.call('chat.postMessage', { channel: thread.channel, thread_ts: thread.threadTs, text: message });
    }
    const uploaded = [];
    for (const file of files) {
      const slot = await this.call('files.getUploadURLExternal', {
        filename: file.name,
        length: String(file.data.byteLength),
      });
      // The upload URL is pre-signed, so the token is not sent with it.
      const response = await fetch(slot.upload_url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/octet-stream' },
        body: /** @type {any} */ (file.data),
        signal: AbortSignal.timeout(300_000),
      });
      if (!response.ok) throw new Error(`Uploading ${file.name} failed with HTTP ${response.status}.`);
      uploaded.push({ id: slot.file_id, title: file.name });
    }
    return this.call('files.completeUploadExternal', {
      files: JSON.stringify(uploaded),
      channel_id: thread.channel,
      thread_ts: thread.threadTs,
      initial_comment: message,
    });
  }
}

module.exports = { MAX_FILE_BYTES, MAX_FILES, SlackClient, buildMessage, escapeText, parseThreadLink };
