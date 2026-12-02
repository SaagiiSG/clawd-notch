// Tells Clawd Notch which terminals live in this window, shows one when Clawd Notch asks,
// and types prompts sent from the phone into the right one.
const vscode = require('vscode');
const http = require('http');

const post = (path, data, timeout) => new Promise((resolve, reject) => {
  const body = JSON.stringify(data);
  const req = http.request({ host: '127.0.0.1', port: 47474, path, method: 'POST', timeout,
    headers: { 'Content-Length': Buffer.byteLength(body) } }, (res) => {
    let out = '';
    res.on('data', (c) => { out += c; });
    res.on('end', () => { try { resolve(JSON.parse(out || '{}')); } catch { resolve({}); } });
  });
  req.on('timeout', () => req.destroy(new Error('timeout')));
  req.on('error', reject);  // Clawd Notch isn't running
  req.end(body);
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pids = async () => (await Promise.all(vscode.window.terminals.map((t) => t.processId))).filter(Boolean);

exports.activate = async (context) => {
  // VS Code adds this window's id to the link, so opening it lands here and brings this window forward.
  const base = vscode.Uri.parse(`${vscode.env.uriScheme}://saagii.clawd-notch/focus`);
  const link = (await vscode.env.asExternalUri(base)).toString(true);

  context.subscriptions.push(vscode.window.registerUriHandler({
    async handleUri(uri) {
      const pid = Number(new URLSearchParams(uri.query).get('pid'));
      for (const t of vscode.window.terminals) {
        if ((await t.processId) === pid) return t.show();
      }
    },
  }));

  const report = async () => post('/vscode', { link, pids: await pids() }, 3000).catch(() => {});
  report();
  context.subscriptions.push(vscode.window.onDidOpenTerminal(report), vscode.window.onDidCloseTerminal(report));

  // Ask Clawd Notch for prompts typed on the phone. It holds the request until one arrives (or 25 s), then we ask again,
  // which also keeps it up to date on this window's terminals.
  let running = true;
  context.subscriptions.push({ dispose: () => { running = false; } });
  listen(() => running, link);
};

async function listen(running, link) {
  while (running()) {
    const res = await post('/vscode/inbox', { link, pids: await pids() }, 30000).catch(() => null);
    if (!Array.isArray(res?.messages)) { await sleep(3000); continue; }  // not running, or an older Clawd Notch that answers at once
    for (const m of res.messages || []) {
      for (const t of vscode.window.terminals) {
        if ((await t.processId) !== m.pid) continue;
        // As a paste, so a multi-line prompt arrives whole instead of each line being sent on its own; then Enter.
        t.sendText(`\x1b[200~${m.text}\x1b[201~`, false);
        await sleep(150);
        t.sendText('\r', false);
      }
    }
  }
}
