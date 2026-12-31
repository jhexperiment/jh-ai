const assert = require('node:assert/strict');
const { createServer } = require('node:http');
const { test } = require('node:test');
const { SlackClient, buildMessage, escapeText, parseThreadLink } = require('../src/slack');

const THREAD = { channel: 'C0ABC', threadTs: '1798696724.167809' };

async function withSlack(reply, run) {
  const requests = [];
  const server = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const request = { path: req.url, auth: req.headers.authorization, body: Buffer.concat(chunks).toString() };
    requests.push(request);
    const { status = 200, ...body } = reply(request, `http://127.0.0.1:${server.address().port}`);
    res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    await run(new SlackClient('xoxp-test', `http://127.0.0.1:${server.address().port}/api`), requests);
  } finally {
    server.close();
  }
}

test('parses message links and uses the parent for replies', () => {
  assert.partialDeepStrictEqual(parseThreadLink(' https://jh.slack.com/archives/C0ABC/p1798696724167809 '), THREAD);
  assert.partialDeepStrictEqual(
    parseThreadLink('https://jh.slack.com/archives/C0ABC/p1798699999000100?thread_ts=1798696724.167809&cid=C0ABC'),
    THREAD
  );
});

test('rejects links that are not Slack messages', () => {
  for (const link of [
    '',
    'C0ABC',
    'https://jh.slack.com/archives/C0ABC',
    'https://slack.com.evil.test/archives/C0ABC/p1798696724167809',
    'https://jh.slack.com/archives/C0ABC/p1798696724167809?thread_ts=bad',
  ]) {
    assert.equal(parseThreadLink(link), undefined, link);
  }
});

test('escapes control characters but keeps user mentions', () => {
  assert.equal(escapeText('a < b && c <@U123> <!channel>'), 'a &lt; b &amp;&amp; c <@U123> &lt;!channel&gt;');
});

test('lists attachment sources under the message', () => {
  assert.equal(buildMessage(' why? ', ['scripts/a.sh lines 1-2']), 'why?\n\nFrom the IDE:\n• `scripts/a.sh lines 1-2`');
});

test('posts plain text to the thread', async () => {
  await withSlack(() => ({ ok: true }), async (slack, requests) => {
    await slack.send(THREAD, 'hello', []);
    assert.equal(requests.length, 1);
    assert.equal(requests[0].path, '/api/chat.postMessage');
    assert.deepEqual(Object.fromEntries(new URLSearchParams(requests[0].body)), {
      channel: 'C0ABC',
      thread_ts: '1798696724.167809',
      text: 'hello',
    });
  });
});

test('shares every file in one message and keeps the token off the upload URL', async () => {
  let id = 0;
  const reply = ({ path }, base) =>
    path.endsWith('getUploadURLExternal') ? { ok: true, file_id: `F${++id}`, upload_url: `${base}/upload/${id}` } : { ok: true };
  await withSlack(reply, async (slack, requests) => {
    const file = (name) => ({ name, source: name, data: new TextEncoder().encode(`${name} ✓`) });
    await slack.send(THREAD, 'look', [file('a.md'), file('b.md')]);
    const uploads = requests.filter((r) => r.path.startsWith('/upload/'));
    assert.deepEqual(uploads.map((r) => [r.body, r.auth]), [['a.md ✓', undefined], ['b.md ✓', undefined]]);
    const reserved = new URLSearchParams(requests[0].body);
    assert.equal(reserved.get('length'), '8');
    const completed = requests.filter((r) => r.path.endsWith('completeUploadExternal'));
    assert.equal(completed.length, 1);
    const body = new URLSearchParams(completed[0].body);
    assert.deepEqual(JSON.parse(body.get('files')).map((f) => f.id), ['F1', 'F2']);
    assert.equal(body.get('thread_ts'), THREAD.threadTs);
    assert.match(body.get('initial_comment'), /^look\n\nFrom the IDE:/);
  });
});

test('explains Slack errors', async () => {
  await withSlack(() => ({ ok: false, error: 'missing_scope' }), (slack) =>
    assert.rejects(slack.send(THREAD, 'hi', []), /files:write/));
  await withSlack(() => ({ status: 429 }), (slack) => assert.rejects(slack.send(THREAD, 'hi', []), /rate limiting/));
});
