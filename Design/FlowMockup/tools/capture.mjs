#!/usr/bin/env node
// 플로우 목업 HTML을 헤드리스 Chrome에서 가상 시계로 프레임 단위 캡처한다.
// 맥 화면을 쓰지 않는다. 컴퓨터 속도와 상관없이 같은 프레임이 나온다.
//
// 사용:
//   node capture.mjs --page <html 경로> --out <프레임 폴더> [--fps 15] [--scale 2]
//                    [--width 980] [--height 664] [--selector #frame] [--seconds N] [--hash s12]
//
// 페이지 계약 (references/page-contract.md):
//   - 불러오자마자 0단계부터 자동 재생한다.
//   - 시간 진행은 setTimeout과 CSS transition/animation만 쓴다 (requestAnimationFrame 금지).
//   - window.__TOTAL 에 전체 길이(ms)를 둔다. 없으면 --seconds 필수.
//   - 캡처할 영역은 --selector 요소이고 크기는 --width x --height 이다.
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, rmSync, existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

if (typeof WebSocket === 'undefined') { console.error('Node 22 이상이 필요하다(내장 WebSocket). 지금: ' + process.version + '. 예: PATH=/opt/homebrew/bin:$PATH node ...'); process.exit(2); }
const args = Object.fromEntries(process.argv.slice(2).reduce((a, v, i, arr) => (v.startsWith('--') ? a.concat([[v.slice(2), arr[i + 1]]]) : a), []));
if (!args.page || !args.out) { console.error('사용: node capture.mjs --page <html> --out <폴더> [--fps 15] [--scale 2]'); process.exit(2); }
const PAGE = 'file://' + resolve(args.page) + (args.hash ? '#' + args.hash : '');
const OUT = resolve(args.out) + '/';
const FPS = +(args.fps || 15), DSF = +(args.scale || 2);
const W = +(args.width || 980), H = +(args.height || 664), SEL = args.selector || '#frame';
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
if (!existsSync(CHROME)) { console.error('Chrome을 찾지 못했다: ' + CHROME + ' (CHROME 환경변수로 경로 지정)'); process.exit(2); }
const PORT = 9300 + Math.floor(Math.random() * 600);
const PROF = OUT.replace(/\/$/, '') + '.chrome-profile';
rmSync(OUT, { recursive: true, force: true });
mkdirSync(OUT, { recursive: true });

// 가상 시계: setTimeout·performance.now를 바꾸고, 모든 애니메이션을 멈춘 채 currentTime을 직접 정한다.
const VCLOCK = `(() => {
  let vt = 0, seq = 0; const q = [];
  window.setTimeout = (fn, ms, ...a) => { const id = ++seq; q.push({ id, due: vt + (ms || 0), fn, a }); return id; };
  window.clearTimeout = (id) => { const k = q.findIndex(x => x.id === id); if (k >= 0) q.splice(k, 1); };
  window.setInterval = () => { throw new Error('launchduck-mock: setInterval 대신 setTimeout을 쓴다'); };
  performance.now = () => vt;
  Date.now = () => 1700000000000 + vt;
  window.requestAnimationFrame = () => 0;
  const starts = new Map();
  function sync() { for (const a of document.getAnimations()) { if (!starts.has(a)) starts.set(a, vt); a.pause(); a.currentTime = vt - starts.get(a); } }
  window.__adv = (dt) => {
    const end = vt + dt;
    for (;;) {
      q.sort((x, y) => x.due - y.due || x.id - y.id);
      const n = q[0]; if (!n || n.due > end) break;
      q.shift(); vt = n.due; sync(); n.fn(...n.a); sync();
    }
    vt = end; sync(); return vt;
  };
})();`;

const chrome = spawn(CHROME, [
  '--headless=new', '--remote-debugging-port=' + PORT, '--user-data-dir=' + PROF,
  '--window-size=' + W + ',' + (H + 40), '--hide-scrollbars', '--force-device-scale-factor=' + DSF, '--force-color-profile=srgb',
  '--allow-file-access-from-files', '--no-first-run', '--no-default-browser-check', 'about:blank',
], { stdio: 'ignore' });

try {
  let pageWs;
  for (let k = 0; k < 50 && !pageWs; k++) {
    await sleep(200);
    try { const l = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json(); pageWs = l.find(t => t.type === 'page')?.webSocketDebuggerUrl; } catch {}
  }
  if (!pageWs) throw new Error('Chrome 디버그 연결 실패');
  const ws = new WebSocket(pageWs);
  await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
  let id = 0; const pend = new Map(); const waiters = [];
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.j(new Error(JSON.stringify(m.error))) : p.r(m.result); }
    else if (m.method) waiters.filter(w => w.ev === m.method).forEach(w => { waiters.splice(waiters.indexOf(w), 1); w.r(m.params); });
  };
  const send = (method, params = {}) => new Promise((r, j) => { const i = ++id; pend.set(i, { r, j }); ws.send(JSON.stringify({ id: i, method, params })); });
  const once = (ev) => new Promise(r => waiters.push({ ev, r }));
  const ev = async (expr) => { const x = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }); if (x.exceptionDetails) throw new Error(JSON.stringify(x.exceptionDetails)); return x.result.value; };
  const errors = [];
  await send('Runtime.enable');
  ws.addEventListener('message', (e) => { const m = JSON.parse(e.data); if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); });

  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: W, height: H + 40, deviceScaleFactor: DSF, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: VCLOCK });
  const loaded = once('Page.loadEventFired');
  await send('Page.navigate', { url: PAGE });
  await loaded;
  await ev('document.fonts.ready.then(() => 1)');
  if (errors.length) throw new Error('페이지 스크립트 오류: ' + errors.join(' | '));
  const rect = await ev(`(() => { const el = document.querySelector(${JSON.stringify(SEL)}); if (!el) return null; const r = el.getBoundingClientRect(); return { x: r.left, y: r.top, w: r.width, h: r.height }; })()`);
  if (!rect) throw new Error('캡처 영역을 찾지 못했다: ' + SEL);
  if (Math.round(rect.w) !== W || Math.round(rect.h) !== H) console.warn(`주의: ${SEL} 크기가 ${rect.w}x${rect.h} 이다 (기대 ${W}x${H}). 배율이 걸렸는지 확인한다.`);
  const total = await ev('window.__TOTAL || 0');
  const secs = args.seconds ? +args.seconds : total / 1000;
  if (!secs) throw new Error('window.__TOTAL이 없다. --seconds로 길이를 준다.');
  const N = Math.round(secs * FPS), dt = 1000 / FPS;
  const clip = { x: rect.x, y: rect.y, width: W, height: H, scale: 1 };
  const t0 = Date.now();
  for (let f = 0; f < N; f++) {
    if (f > 0) await ev(`__adv(${dt})`);
    const shot = await send('Page.captureScreenshot', { format: 'png', clip, captureBeyondViewport: false });
    writeFileSync(OUT + String(f).padStart(5, '0') + '.png', Buffer.from(shot.data, 'base64'));
  }
  if (errors.length) throw new Error('재생 중 스크립트 오류: ' + errors.join(' | '));
  console.log(`프레임 ${N}장 (${secs.toFixed(1)}초, ${FPS}fps, ${W * DSF}x${H * DSF}) ${((Date.now() - t0) / 1000).toFixed(1)}초 걸림 → ${OUT}`);
  ws.close();
} finally {
  chrome.kill('SIGTERM');
  await sleep(300);
  rmSync(PROF, { recursive: true, force: true });
}
