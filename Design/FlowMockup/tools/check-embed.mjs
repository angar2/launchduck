#!/usr/bin/env node
// README(마크다운)에 넣은 GIF가 실제로 보이고 움직이는지 확인한다.
// 1) gh가 있으면 GitHub 마크다운 API로 변환한다 (GitHub이 지우는 태그·속성까지 반영). 없으면 <img> 태그만 뽑아 쓴다.
// 2) 헤드리스 Chrome으로 열어 각 GIF의 로드 여부, 표시 크기, 6초 사이 화면 변화를 잰다.
// 사용: node check-embed.mjs <README.md> [--repo owner/name] [--shots <폴더>]
import { spawn, execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs';
import { resolve, dirname, join } from 'node:path';
import { tmpdir } from 'node:os';
import { setTimeout as sleep } from 'node:timers/promises';

if (typeof WebSocket === 'undefined') { console.error('Node 22 이상이 필요하다(내장 WebSocket). 지금: ' + process.version + '. 예: PATH=/opt/homebrew/bin:$PATH node ...'); process.exit(2); }
const argv = process.argv.slice(2);
const md = resolve(argv[0] || '');
const opt = (k) => { const i = argv.indexOf('--' + k); return i >= 0 ? argv[i + 1] : null; };
const repo = opt('repo');
const shots = opt('shots');
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const text = readFileSync(md, 'utf8');

let body, via;
try {
  const a = ['api', 'markdown', '-f', 'text=' + text, '-f', 'mode=gfm'];
  if (repo) a.push('-f', 'context=' + repo);
  body = execFileSync('gh', a, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  via = 'GitHub 마크다운 API';
} catch {
  body = (text.match(/<img[^>]*>/g) || []).join('\n') + '\n' + [...text.matchAll(/!\[([^\]]*)\]\(([^)\s]+)\)/g)].map(m => `<img src="${m[2]}" alt="${m[1]}">`).join('\n');
  via = 'img 태그 추출 (gh 없음, GitHub 정화 규칙은 미반영)';
}
const work = join(tmpdir(), 'launchduck-mock-embed-' + process.pid);
mkdirSync(work, { recursive: true });
const page = join(work, 'page.html');
writeFileSync(page, `<!doctype html><meta charset="utf-8"><base href="file://${dirname(md)}/"><style>body{margin:0;background:#fff;font:16px -apple-system,sans-serif}article{box-sizing:border-box;max-width:880px;margin:0 auto;padding:32px}article img{max-width:100%;box-sizing:content-box}</style><article>${body}</article>`);

const PORT = 9700 + Math.floor(Math.random() * 200);
const chrome = spawn(CHROME, ['--headless=new', '--remote-debugging-port=' + PORT, '--user-data-dir=' + join(work, 'prof'), '--allow-file-access-from-files', '--hide-scrollbars', 'about:blank'], { stdio: 'ignore' });
let fail = false;
try {
  let u; for (let k = 0; k < 50 && !u; k++) { await sleep(200); try { u = (await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json()).find(t => t.type === 'page')?.webSocketDebuggerUrl; } catch {} }
  const ws = new WebSocket(u); await new Promise(r => ws.onopen = r);
  let id = 0; const P = new Map(); ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && P.has(m.id)) { P.get(m.id)(m.result); P.delete(m.id); } };
  const send = (method, params = {}) => new Promise(r => { const i = ++id; P.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  const ev = async x => (await send('Runtime.evaluate', { expression: x, returnByValue: true, awaitPromise: true })).result.value;
  await send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 1600, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: 'file://' + page });
  await sleep(2500);
  const imgs = await ev(`Promise.all([...document.images].filter(i => /\\.gif(\\?|$)/i.test(i.getAttribute('src'))).map(async (i, k) => { await i.decode().catch(() => {}); i.scrollIntoView(); const r = i.getBoundingClientRect(); return { k, src: i.getAttribute('src'), ok: i.complete && i.naturalWidth > 0, natural: [i.naturalWidth, i.naturalHeight], shown: [Math.round(r.width), Math.round(r.height)], y: Math.round(r.top + scrollY), alt: i.alt }; }))`);
  console.log('변환: ' + via);
  if (!imgs.length) { console.log('GIF가 하나도 없다'); fail = true; }
  for (const g of imgs) {
    const clip = { x: 0, y: g.y, width: 1000, height: Math.max(1, g.shown[1]), scale: 1 };
    const a = (await send('Page.captureScreenshot', { format: 'png', clip, captureBeyondViewport: true })).data;
    await sleep(6000);
    const b = (await send('Page.captureScreenshot', { format: 'png', clip, captureBeyondViewport: true })).data;
    const moving = a !== b;
    if (shots) { mkdirSync(shots, { recursive: true }); writeFileSync(join(shots, `gif${g.k}-a.png`), Buffer.from(a, 'base64')); writeFileSync(join(shots, `gif${g.k}-b.png`), Buffer.from(b, 'base64')); }
    console.log(`${g.src}: 로드 ${g.ok ? '됨' : '실패'}, 원본 ${g.natural.join('x')}, 표시 ${g.shown.join('x')}, 6초 사이 화면 ${moving ? '바뀜(재생 중)' : '그대로(정지?)'}, alt ${g.alt ? g.alt.length + '자' : '없음'}`);
    if (!g.ok || !moving || !g.alt) fail = true;
  }
  ws.close();
} finally {
  chrome.kill('SIGTERM'); await sleep(300); rmSync(work, { recursive: true, force: true });
}
process.exit(fail ? 1 : 0);
