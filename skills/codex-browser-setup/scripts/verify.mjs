import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { once } from 'node:events';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';

// Exercise the same stdio endpoint as Codex. Only run a disposable profile.
const [kind, ...args] = process.argv.slice(2);
assert(['devtools', 'playwright'].includes(kind));
assert(args.includes('--isolated') && args.includes('--headless'));
const child = spawn(process.execPath, args, {
  windowsHide: true, stdio: ['pipe', 'pipe', 'inherit'],
  env: { ...process.env, CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS: '1' },
});
const ended = once(child, 'exit');
const lines = createInterface({input: child.stdout})[Symbol.asyncIterator]();
let sequence = 0;
function send(packet) {
  child.stdin.write(JSON.stringify({jsonrpc:'2.0', ...packet}) + '\n');
}
async function request(method, params) {
  const id = ++sequence;
  send({method, params, id});
  for (;;) {
    const {done, value} = await lines.next();
    assert(!done, 'MCP exited during ' + method);
    const packet = JSON.parse(value);
    if (packet.id !== id) continue;
    if (packet.error) throw Error(packet.error.message);
    return packet.result;
  }
}
async function tool(name, params = {}) {
  const result = await request('tools/call', {name, arguments: params});
  const text = result.content.map(item => item.text).join('\n');
  if (result.isError) throw Error(name + ': ' + text.slice(0, 400));
  return text;
}
const limit = setTimeout(() => {
  console.error('MCP test timed out');
  child.stdin.end();
  process.exitCode = 1;
  setTimeout(() => child.kill(), 2500).unref();
}, 60000);
try {
  const server = await request('initialize', {
    protocolVersion:'2025-06-18', capabilities:{},
    clientInfo:{name:'codex-browser-setup',version:'1.0.0'},
  });
  send({method:'notifications/initialized'});
  const tools = (await request('tools/list', {})).tools.map(t => t.name);
  if (kind === 'devtools') {
    assert(tools.includes('click') && tools.includes('take_snapshot'));
    const html = '<button onclick="this.textContent=6*7">PressMe</button>';
    const pages = await tool('new_page', {url:'data:text/html,' + encodeURIComponent(html)});
    const pageId = Number(pages.match(/^(\d+): data:text\/html/m)?.[1]);
    const before = await tool('take_snapshot', {pageId});
    const uid = before.match(/uid=(\S+) (?:.* )?button "PressMe"/)?.[1];
    assert(uid, 'Button missing in Chrome snapshot');
    await tool('click', {uid, pageId});
    assert.match(await tool('take_snapshot', {pageId}), /button "42"/);
    console.log('PASS Chrome DevTools MCP: new_page -> take_snapshot -> click -> button 42');
  } else {
    assert(tools.includes('browser_snapshot'));
    await tool('browser_navigate', {url:'about:blank'});
    await tool('browser_snapshot');
    console.log('PASS Playwright MCP: browser_navigate -> browser_snapshot');
  }
  console.log(server.serverInfo.name, server.serverInfo.version);
} finally {
  clearTimeout(limit);
  child.stdin.end();
  await Promise.race([ended, delay(4000, null, {ref:false})]);
  if (child.exitCode === null && !child.signalCode) child.kill();
}
