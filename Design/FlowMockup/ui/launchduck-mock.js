/*
 * Launchduck 화면 모형과 재생 장치. 시나리오(scenarios/<이름>/scenario.js)를 받아 한 화면으로 재생한다.
 *   LDMock.run({ lang: 'en'|'ko', scenario: window.SCENARIO, root: <요소> })
 * 규칙: 시간 진행은 setTimeout과 CSS 전환·애니메이션만 쓴다(requestAnimationFrame 금지).
 * 화면은 상태 하나만 보고 다시 그린다. 화면 문구(UI)는 실제 앱이 한국어뿐이라 항상 한국어이고, 자막·예시 데이터만 언어판마다 다르다.
 */
(function () {
  'use strict';
  var NONE = '미분류', DAYN = ['일', '월', '화', '수', '목', '금', '토'];
  var CHEV = '<svg viewBox="0 0 10 10" fill="currentColor"><path d="M1 3l4 4 4-4z"/></svg>';
  var FOLDER = '<svg viewBox="0 0 12 10" fill="currentColor"><path d="M1 1.5C1 .9 1.4.5 2 .5h2.6c.3 0 .6.1.8.4l.6.8H10c.6 0 1 .4 1 1V8c0 .6-.4 1-1 1H2c-.6 0-1-.4-1-1V1.5z"/></svg>';
  var RESTART = '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M10 6a4 4 0 1 1-1.2-2.85"/><path d="M10 1.8v2.4H7.6"/></svg>';
  var SPIN = '<svg class="spin" viewBox="0 0 10 10"><circle cx="5" cy="5" r="3.5" fill="none" stroke="currentColor" stroke-width="1.6" stroke-dasharray="14 8" stroke-linecap="round"/></svg>';
  var PLAY = '<svg viewBox="0 0 10 10" fill="currentColor"><path d="M2 1.2v7.6c0 .4.4.6.7.4l6-3.8c.3-.2.3-.6 0-.8l-6-3.8c-.3-.2-.7 0-.7.4z"/></svg>';
  var MOUSE = '<svg class="mouse" id="mouse" viewBox="0 0 17 25" aria-hidden="true"><path d="M1 1v19.5l4.6-4.4 3.2 7.4 3-1.3-3.1-7.2H15L1 1Z" fill="#000" stroke="#fff" stroke-width="1.3" stroke-linejoin="round"/></svg>';
  var REST = { x: 784, y: 520 };

  function esc(t) { return String(t).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function setHTML(el, html) { if (el.__html !== html) { el.innerHTML = html; el.__html = html; } }

  // ── 앱 화면 글자 규칙(앱 코드와 같다) ──
  function schedText(j) {
    if (j.kind === 'calendar') {
      var d = j.days.length === 7 ? '매일' : (j.days.join() === '1,2,3,4,5' ? '평일' : j.days.map(function (x) { return DAYN[x]; }).join('·') + '요일');
      var h = +j.time.split(':')[0], m = +j.time.split(':')[1];
      return d + ' ' + (h < 12 ? '오전' : '오후') + ' ' + (h % 12 || 12) + ':' + (m < 10 ? '0' : '') + m;
    }
    if (j.kind === 'interval') return j.every + j.unit + '마다';
    if (j.kind === 'keepalive') return '상시 유지';
    return '로그인 시';
  }
  function statusInfo(j) {
    if (!j.enabled) return { cls: 'off', text: '꺼짐' };
    if (j.status === 'running') return { cls: 'running', text: '실행 중' + (j.pid ? ' · PID ' + j.pid : '') };
    if (j.status === 'failed') return { cls: 'failed', text: '마지막 실행 실패 (종료 코드 ' + j.exit + ')' };
    if (j.status === 'ok') return { cls: 'ok', text: '완료됨' };
    return { cls: 'idle', text: '대기 중' };
  }
  function sizeText(lines) {
    var b = 0; lines.forEach(function (l) { b += l[0].length + l[2].length + 2; });
    return b < 1024 ? b + ' B' : (b / 1024).toFixed(1) + ' KB';
  }
  function sortById(a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; }
  function groupsOf(list) {
    var groups = {}, names = [];
    list.slice().sort(sortById).forEach(function (j) { var g = j.project || NONE; if (!groups[g]) { groups[g] = []; names.push(g); } groups[g].push(j); });
    names.sort(function (a, b) { return (a === NONE) - (b === NONE) || a.toLowerCase().localeCompare(b.toLowerCase()); });
    return { groups: groups, names: names };
  }

  // ── 설정 파일(plist) 내용: plutil -p 모양, 키는 알파벳순 ──
  function plistObj(j) {
    var o = { Label: j.id, ProgramArguments: j.args };
    if (j.kind === 'calendar') {
      var h = +j.time.split(':')[0], m = +j.time.split(':')[1];
      o.StartCalendarInterval = j.days.length === 7 ? { Hour: h, Minute: m } : j.days.map(function (d) { return { Hour: h, Minute: m, Weekday: d }; });
    }
    if (j.kind === 'interval') o.StartInterval = j.every * (j.unit === '분' ? 60 : 3600);
    if (j.kind === 'keepalive') { o.KeepAlive = true; o.RunAtLoad = true; }
    if (j.kind === 'load') o.RunAtLoad = true;
    if (j.logPath) { o.StandardOutPath = j.logPath; o.StandardErrorPath = j.logPath; }
    return o;
  }
  function pp(v, ind) {
    var pad = new Array(ind + 1).join('  ');
    if (Array.isArray(v)) return '[\n' + v.map(function (x, i) { return pad + '  <i class="n">' + i + '</i> => ' + pp(x, ind + 1); }).join('\n') + '\n' + pad + ']';
    if (v && typeof v === 'object') return '{\n' + Object.keys(v).sort(function (a, b) { return a.toLowerCase() < b.toLowerCase() ? -1 : 1; }).map(function (k) { return pad + '  <i class="k">"' + k + '"</i> => ' + pp(v[k], ind + 1); }).join('\n') + '\n' + pad + '}';
    if (typeof v === 'string') return '<i class="s">"' + esc(v) + '"</i>';
    return '<i class="n">' + v + '</i>';
  }

  function run(opts) {
    var LANG = opts.lang, SC = opts.scenario, root = opts.root || document.getElementById('root');
    document.documentElement.lang = LANG;
    document.documentElement.classList.toggle('dark', (opts.theme || 'dark') === 'dark');
    var CAPS = SC.captions[LANG], KEYS = SC.keyLabels[LANG];

    // ── 화면 틀 ──
    root.innerHTML =
      '<div class="frame" id="frame"><div class="stage" id="stage">' +
      '<div class="orb a"></div><div class="orb b"></div>' +
      '<div class="menubar"><div class="mb-l"><b>Launchduck</b><span class="mb-menu">작업</span></div><div class="r">' +
      '<span class="mb-sys"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><path d="M1.5 6a9.5 9.5 0 0 1 13 0M3.7 8.4a6.3 6.3 0 0 1 8.6 0M5.9 10.8a3.1 3.1 0 0 1 4.2 0"/><circle cx="8" cy="13" r=".7" fill="currentColor"/></svg></span>' +
      '<span class="mb-sys"><svg viewBox="0 0 22 16" fill="none" stroke="currentColor" stroke-width="1.3"><rect x="1" y="3" width="17" height="10" rx="3"/><rect x="3" y="5" width="11" height="6" rx="1.5" fill="currentColor" stroke="none"/><path d="M19.5 6.5v3" stroke-linecap="round"/></svg></span>' +
      '<span>' + esc(SC.clock) + '</span></div></div>' +
      '<main class="window glass" id="win"><aside class="pane list"><div class="lights"><i></i><i></i><i></i></div><div class="scroll" id="list"></div></aside>' +
      '<section class="right"><div class="titlebar"><div class="title">Launchduck</div>' +
      '<div class="seg" id="tabs"><button id="tab-mine">내 작업<span class="c" id="cMine"></span></button><button id="tab-others">그 외<span class="c" id="cOthers"></span></button></div></div>' +
      '<section class="detail" id="detail"></section></section>' +
      '<div class="sheet-bg" id="sheet"><div class="sheet glass" id="sheetBox"></div></div><div class="toast glass" id="toast"></div></main>' +
      '<div class="ctx glass" id="ctx"></div>' + MOUSE + '</div>' +
      '<div class="band"><div class="cap"><span class="t" id="capT"></span><span class="k" id="capK"></span></div></div></div>';
    var $ = function (id) { return document.getElementById(id); };

    // ── 시나리오 → 단계 목록과 상태 목록 ──
    var STEPS = [], H = {
      job: function (s, id) { return s.jobs.filter(function (j) { return j.id === id; })[0]; },
      tr: function (o) { return o && typeof o === 'object' && !Array.isArray(o) && (o.en !== undefined || o.ko !== undefined) ? o[LANG] : o; }
    };
    function S(scene, dur, cap, key, fn, m, click) { STEPS.push({ scene: scene, dur: dur, cap: cap, key: key || '', fn: fn || function () {}, m: m || null, click: !!click }); }
    var init = { tab: 'mine', sel: '', closed: {}, jobs: [], sheet: null, ctx: null, toast: '', hov: '' };
    SC.jobs.forEach(function (d) {
      var j = JSON.parse(JSON.stringify(d));
      j.desc = H.tr(d.desc) || ''; j.logs = (H.tr(d.logs) || []).map(function (l) { return [l[0], l[1], H.tr(l[2])]; });
      if (j.origin === undefined) j.origin = '';
      init.jobs.push(j);
    });
    init.sel = SC.start;
    SC.build(S, H);
    var STATES = [], cur = init;
    STEPS.forEach(function (st) { var n = JSON.parse(JSON.stringify(cur)); st.fn(n, H); STATES.push(n); cur = n; });
    var TOTAL = STEPS.reduce(function (a, s) { return a + s.dur; }, 0);
    window.__TOTAL = TOTAL;

    // ── 화면 그리기: 상태 하나만 보고 그린다. prev가 있으면 스위치가 미끄러지게 한다 ──
    function rowHtml(s, j) {
      var st = statusInfo(j), sub = j.desc || j.origin;
      return '<div class="row' + (j.id === s.sel ? ' sel' : '') + (s.ctx && s.ctx.id === j.id ? ' ctxrow' : '') + '" id="row-' + j.id + '"><span class="dot ' + st.cls + '"></span>' +
        '<div class="t"><div class="nm"><b>' + esc(j.id) + '</b>' + ((j.kind === 'calendar' || j.kind === 'interval') ? '<small>' + esc(schedText(j)) + '</small>' : '') + '</div>' +
        (sub ? '<span class="d2">' + esc(sub) + '</span>' : '') + '</div></div>';
    }
    function detailHtml(s, prev) {
      var j = H.job(s, s.sel); if (!j) return '';
      var pj = prev && H.job(prev, s.sel);
      var st = statusInfo(j), ro = !j.mine, keep = j.kind === 'keepalive', editable = j.mine && (j.kind === 'calendar' || j.kind === 'interval');
      var busy = j.enabled && j.status === 'running' && !keep;
      var slide = pj && pj.enabled !== j.enabled ? (j.enabled ? ' slide-on' : ' slide-off') : '';
      var hov = function (id) { return s.hov === id ? ' hov' : ''; };
      var desc = ro ? (j.origin ? '<span class="desc-static">' + esc(j.origin) + '</span>' : '')
        : '<span class="desc-line' + (j.desc ? '' : ' empty') + '">' + esc(j.desc) + '</span>';
      var proj = ro ? '' : '<span class="chip-proj">' + FOLDER + esc(j.project || NONE) + '</span>';
      var html =
        '<div class="d-head"><div class="top-row"><h2>' + esc(j.id) + '</h2><div class="sw-wrap">' +
        (ro ? '' : '<button class="btn run' + (busy ? ' busy' : '') + hov('bRun') + '" id="bRun" ' + ((!j.enabled || busy) ? 'disabled' : '') + '>' + (busy ? SPIN : (keep ? RESTART : PLAY)) + '</button>') +
        '<button class="switch' + (j.enabled ? ' on' : '') + slide + hov('bSw') + '" id="bSw"></button></div></div>' +
        '<div class="sched-line"><span class="pill ' + st.cls + '"><span class="dot ' + st.cls + '"></span>' + esc(st.text) + '</span>' + proj +
        (editable ? '<button class="sched-btn' + hov('bSched') + '" id="bSched">' + esc(schedText(j)) + '</button>' : '<span class="sched-inline">' + esc(schedText(j)) + '</span>') + '</div>' +
        '<div class="desc-row">' + desc + '</div></div>' +
        '<div class="pane card plcard"><div class="pl-h"><b>설정</b><span class="pth mid" data-full="' + esc(j.plist) + '">' + esc(j.plist) + '</span>' + CHEV + '</div><div class="term plist">' + pp(plistObj(j), 0) + '</div></div>';
      if (j.logPath) {
        html += '<div class="pane card log-card"><h4><span class="lt">로그</span><span class="path"><span class="mid" data-full="' + esc(j.logPath) + '">' + esc(j.logPath) + '</span><span class="sz"> · ' + sizeText(j.logs) + '</span></span>' + CHEV + '</h4>' +
          '<div class="term" id="term">' + j.logs.map(function (l) { return '<div><span class="d">' + esc(l[0]) + ' </span><span class="' + l[1] + '">' + esc(l[2]) + '</span></div>'; }).join('') + '</div></div>';
      }
      return html;
    }
    function sheetHtml(sh, j) {
      var fld = function (key) { return '<div class="numf">' + esc(sh[key]) + (sh.focus === key ? '<span class="caret"></span>' : '') + '</div>'; };
      return '<h3>일정 수정</h3><div class="sub">' + esc(j.id) + '</div>' +
        '<div class="field"><label>종류</label><div class="seg"><button class="on">정해진 시각</button><button>일정 간격</button></div></div>' +
        '<div class="field two"><div class="col"><label>시각</label><div class="row1">' + fld('hh') + '<span class="colon">:</span>' + fld('mm') + '</div></div>' +
        '<div class="col"><label>요일</label><div class="row1"><div class="days">' + DAYN.map(function (d, i) { return '<span class="' + (sh.days.indexOf(i) >= 0 ? 'on' : '') + '">' + d + '</span>'; }).join('') + '</div></div></div></div>' +
        '<div class="foot"><button class="btn" id="sCancel">취소</button><button class="btn primary" id="sSave">저장</button></div>';
    }
    function fitMid() {
      Array.prototype.forEach.call(document.querySelectorAll('.mid'), function (el) {
        var full = el.getAttribute('data-full'); el.textContent = full;
        if (el.scrollWidth <= el.clientWidth) return;
        var lo = 0, hi = full.length - 1, best = '…';
        while (lo <= hi) {
          var keep = (lo + hi) >> 1, head = Math.ceil(keep * 0.4), tail = keep - head;
          el.textContent = full.slice(0, head) + '…' + full.slice(full.length - tail);
          if (el.scrollWidth <= el.clientWidth) { best = el.textContent; lo = keep + 1; } else { hi = keep - 1; }
        }
        el.textContent = best;
      });
    }
    function rel(el) { var a = $('stage').getBoundingClientRect(), r = el.getBoundingClientRect(); return { x: r.left - a.left, y: r.top - a.top, w: r.width, h: r.height }; }
    function draw(s, prev) {
      var mine = s.jobs.filter(function (j) { return j.mine; }), others = s.jobs.filter(function (j) { return !j.mine; });
      $('cMine').textContent = mine.length; $('cOthers').textContent = others.length;
      $('tab-mine').className = s.tab === 'mine' ? 'on' : ''; $('tab-others').className = s.tab === 'others' ? 'on' : '';
      var list = '';
      if (s.tab === 'others') list = others.slice().sort(sortById).map(function (j) { return rowHtml(s, j); }).join('');
      else {
        var g = groupsOf(mine);
        list = g.names.map(function (n) {
          return '<div class="group"><div class="group-h">' + esc(n) + '<span class="cnt">' + g.groups[n].length + '</span>' + CHEV + '</div>' + g.groups[n].map(function (j) { return rowHtml(s, j); }).join('') + '</div>';
        }).join('');
      }
      setHTML($('list'), list);
      setHTML($('detail'), detailHtml(s, prev));
      if (s.sheet) setHTML($('sheetBox'), sheetHtml(s.sheet, H.job(s, s.sel)));
      $('sheet').classList.toggle('open', !!s.sheet);
      if (s.toast) $('toast').textContent = s.toast;
      $('toast').classList.toggle('show', !!s.toast);
      var cx = $('ctx');
      if (s.ctx) {
        var row = $('row-' + s.ctx.id);
        if (row) {
          var r = rel(row);
          setHTML(cx, '<button class="' + (s.hov === 'ctxitem' ? 'hov' : '') + '" id="cxMove">' + esc(s.ctx.title) + '</button>');
          cx.style.left = (r.x + 130) + 'px'; cx.style.top = (r.y + r.h / 2) + 'px';
        }
      }
      cx.classList.toggle('show', !!s.ctx);
      fitMid();
      var term = $('term'); if (term) term.scrollTop = term.scrollHeight;
    }

    // ── 마우스: 목표는 좌표가 아니라 화면 요소에서 잰다 ──
    var mouse = $('mouse'), mx = REST.x, my = REST.y;
    function target(m) {
      if (!m) return null;
      if (m === 'rest') return REST;
      var el, r;
      if (typeof m === 'string') el = $(m);
      else if (m[0] === 'row') el = $('row-' + m[1]);
      if (!el) return null;
      r = rel(el);
      if (typeof m !== 'string') return { x: r.x + 130, y: r.y + r.h / 2 };
      if (m === 'sSave' || m === 'cxMove' || m === 'bSw' || m === 'bRun') return { x: r.x + r.w / 2, y: r.y + r.h / 2 };
      if (m === 'bSched') return { x: r.x + r.w / 2, y: r.y + r.h / 2 };
      return { x: r.x + r.w / 2, y: r.y + r.h / 2 };
    }
    function moveMouse(st) {
      var t = target(st.m); if (!t) return 0;
      var dur = Math.min(Math.max(Math.hypot(t.x - mx, t.y - my) * 0.9, 180), Math.min(560, st.dur * 0.6));
      mouse.style.transitionDuration = dur + 'ms';
      mouse.style.transform = 'translate(' + t.x + 'px,' + t.y + 'px)';
      mx = t.x; my = t.y;
      if (st.click) setTimeout(function () {
        var rp = document.createElement('div'); rp.className = 'ripple'; rp.style.left = t.x + 'px'; rp.style.top = t.y + 'px';
        $('stage').appendChild(rp); setTimeout(function () { rp.remove(); }, 500);
      }, dur + 40);
      return dur;
    }
    function render(i, instant) {
      var s = STATES[i], st = STEPS[i];
      $('capT').textContent = CAPS[st.cap]; $('capK').textContent = KEYS[st.key] !== undefined ? KEYS[st.key] : st.key;
      if (st.click && i > 0 && !instant) {
        draw(STATES[i - 1]);
        var dur = moveMouse(st);
        setTimeout(function () { draw(s, STATES[i - 1]); }, dur + 120);
      } else {
        draw(s);
        if (instant) { var t = target(st.m); if (t) { mx = t.x; my = t.y; mouse.style.transitionDuration = '0ms'; mouse.style.transform = 'translate(' + t.x + 'px,' + t.y + 'px)'; } }
        else moveMouse(st);
      }
    }

    // ── 재생: setTimeout만 쓴다 ──
    var i = 0, paused = false, timer = null;
    function resetMouse() { mx = REST.x; my = REST.y; mouse.style.transitionDuration = '0ms'; mouse.style.transform = 'translate(' + REST.x + 'px,' + REST.y + 'px)'; }
    function go(n) {
      clearTimeout(timer);
      if (n === 0) resetMouse();
      i = n; render(i);
      if (!paused) timer = setTimeout(function () { go((i + 1) % STEPS.length); }, STEPS[i].dur);
    }
    function jump(n) { clearTimeout(timer); mouse.style.transitionDuration = '0ms'; i = n; render(n, true); if (!paused) timer = setTimeout(function () { go((i + 1) % STEPS.length); }, STEPS[i].dur); }
    var hm = /^#s(\d+)$/.exec(location.hash || '');
    if (hm) { paused = true; var tgt = Math.min(+hm[1], STEPS.length - 1); for (var w = 0; w <= tgt; w++) { i = w; render(w, true); } mouse.style.transitionDuration = '0ms'; }
    else go(0);
    return { steps: STEPS, total: TOTAL, jump: jump, setPaused: function (p) { paused = p; if (p) clearTimeout(timer); else go(i); }, isPaused: function () { return paused; }, current: function () { return i; } };
  }
  window.LDMock = { run: run };
})();
