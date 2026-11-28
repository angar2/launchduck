/*
 * README 데모 시나리오. 화면 문구(UI)는 실제 앱과 같이 한국어이고, 자막·예시 설명·로그는 영어판과 한국어판이 다르다.
 * 작업 이름은 모두 가짜(com.example.*)다. 실제 작업 이름·경로·실명을 넣지 않는다.
 */
window.SCENARIO = (function () {
  var P = '/Users/example/Library/LaunchAgents/', L = '/Users/example/Library/Logs/';
  function T(en, ko) { return { en: en, ko: ko }; }
  var jobs = [
    { id: 'com.example.blog.publish', mine: true, project: 'Blog Pipeline', kind: 'calendar', time: '09:00', days: [1, 2, 3, 4, 5], enabled: true, status: 'idle',
      desc: T('Publishes the next drafted post every weekday morning', '평일 아침마다 다음 초안 글을 발행한다'),
      args: ['/usr/local/bin/blog-publish', '--next'], plist: P + 'com.example.blog.publish.plist', logPath: L + 'blog-publish.log',
      logs: T([
        ['2026-11-26 09:00:01', '', 'Started: publish next post'], ['2026-11-26 09:00:03', '', 'Checking drafts folder'],
        ['2026-11-26 09:00:04', 'w', 'Warning: missing image alt text'], ['2026-11-26 09:00:09', '', 'Published "Hello, Launchduck"'],
        ['2026-11-26 09:00:09', 'g', 'Done'], ['2026-11-27 09:00:01', '', 'Started: publish next post'],
        ['2026-11-27 09:00:02', '', 'No drafts ready, nothing to publish'], ['2026-11-27 09:00:02', 'g', 'Done']],
      [
        ['2026-11-26 09:00:01', '', '시작: 다음 글 발행'], ['2026-11-26 09:00:03', '', '초안 폴더 확인'],
        ['2026-11-26 09:00:04', 'w', '경고: 이미지 설명 누락'], ['2026-11-26 09:00:09', '', '"안녕, Launchduck" 발행'],
        ['2026-11-26 09:00:09', 'g', '완료'], ['2026-11-27 09:00:01', '', '시작: 다음 글 발행'],
        ['2026-11-27 09:00:02', '', '발행할 초안 없음'], ['2026-11-27 09:00:02', 'g', '완료']]) },
    { id: 'com.example.blog.watcher', mine: true, project: 'Blog Pipeline', kind: 'keepalive', enabled: true, status: 'running', pid: 2707,
      desc: T('Watches the drafts folder and prepares new posts', '초안 폴더를 지켜보다 새 글을 준비한다'),
      args: ['/usr/local/bin/blog-watch'], plist: P + 'com.example.blog.watcher.plist', logPath: L + 'blog-watch.log',
      logs: T([['2026-11-28 08:02:11', '', 'Watching drafts folder'], ['2026-11-28 08:40:52', '', 'New draft found: weekend-notes.md']],
              [['2026-11-28 08:02:11', '', '초안 폴더 감시 시작'], ['2026-11-28 08:40:52', '', '새 초안 발견: weekend-notes.md']]) },
    { id: 'com.example.mail.sync', mine: true, project: 'Mail Helper', kind: 'interval', every: 15, unit: '분', enabled: true, status: 'failed', exit: 1,
      desc: T('Syncs the inbox every 15 minutes', '15분마다 받은 편지함을 동기화한다'),
      args: ['/usr/local/bin/mail-sync'], plist: P + 'com.example.mail.sync.plist', logPath: L + 'mail-sync.log',
      logs: T([['2026-11-28 09:15:01', '', 'Syncing inbox'], ['2026-11-28 09:15:31', 'e', 'Error: connection timed out'], ['2026-11-28 09:15:31', 'e', 'Exit code 1']],
              [['2026-11-28 09:15:01', '', '받은 편지함 동기화 중'], ['2026-11-28 09:15:31', 'e', '오류: 연결 시간 초과'], ['2026-11-28 09:15:31', 'e', '종료 코드 1']]) },
    { id: 'com.example.notes.backup', mine: true, project: 'Notes Backup', kind: 'calendar', time: '23:40', days: [0, 1, 2, 3, 4, 5, 6], enabled: true, status: 'idle',
      desc: T('Copies the notes folder to the backup disk every night', '매일 밤 노트 폴더를 백업 디스크에 복사한다'),
      args: ['/usr/local/bin/notes-backup'], plist: P + 'com.example.notes.backup.plist', logPath: L + 'notes-backup.log',
      logs: T([['2026-11-27 23:40:01', '', 'Copying 128 files'], ['2026-11-27 23:40:09', 'g', 'Backup finished']],
              [['2026-11-27 23:40:01', '', '파일 128개 복사 중'], ['2026-11-27 23:40:09', 'g', '백업 완료']]) },
    { id: 'com.example.notes.cleanup', mine: true, project: 'Notes Backup', kind: 'calendar', time: '03:00', days: [0], enabled: false, status: 'idle',
      desc: T('Removes backups older than 30 days every Sunday', '매주 일요일 30일 지난 백업을 지운다'),
      args: ['/usr/local/bin/notes-cleanup'], plist: P + 'com.example.notes.cleanup.plist', logPath: '', logs: [] },
    { id: 'com.example.photos.indexer', mine: false, project: '', kind: 'interval', every: 1, unit: '시간', enabled: true, status: 'idle', origin: 'ExamplePhotos.app', desc: '',
      args: ['/Applications/ExamplePhotos.app/Contents/MacOS/indexer'], plist: P + 'com.example.photos.indexer.plist', logPath: '', logs: [] },
    { id: 'com.example.updater.agent', mine: false, project: '', kind: 'calendar', time: '14:20', days: [0, 1, 2, 3, 4, 5, 6], enabled: true, status: 'idle', origin: 'ExampleUpdater.app', desc: '',
      args: ['/Applications/ExampleUpdater.app/Contents/MacOS/check'], plist: P + 'com.example.updater.agent.plist', logPath: '', logs: [] },
    { id: 'com.example.vpn.helper', mine: false, project: '', kind: 'load', enabled: true, status: 'ok', origin: 'ExampleVPN.app', desc: '',
      args: ['/Applications/ExampleVPN.app/Contents/MacOS/helper'], plist: P + 'com.example.vpn.helper.plist', logPath: '', logs: [] }
  ];
  // 장면 6에서 AI 에이전트가 앱 밖에서 등록하는 작업
  var NEWJOB = { id: 'com.example.report.weekly', mine: true, project: 'Weekly Report', kind: 'calendar', time: '16:00', days: [5], enabled: true, status: 'idle', origin: '',
    desc: T("Compiles the week's summary every Friday afternoon", '매주 금요일 오후에 한 주 요약을 만든다'),
    args: ['/usr/local/bin/report-weekly'], plist: P + 'com.example.report.weekly.plist', logPath: '', logs: [] };

  return {
    clock: '11월 28일 (토) 오전 9:41',
    start: 'com.example.blog.publish',
    jobs: jobs,
    scenes: {
      en: [['see', 'See every job at a glance', 'Pick a card to read its status, schedule, settings file and log'],
        ['toggle', 'Turn jobs on and off', 'Flip the switch off, then on again'],
        ['run', 'Run a job right now', 'Press play: it runs once and a new log line appears'],
        ['schedule', 'Change the schedule', 'Click the schedule, change 9:00 to 8:00, save'],
        ['move', 'Bring a job into My jobs', 'Right-click a card under Others and move it'],
        ['appear', 'New jobs show up on their own', 'A job registered outside the app appears in a new folder']],
      ko: [['see', '작업 한눈에 보기', '카드를 누르면 상태·일정·설정 파일·로그를 봅니다'],
        ['toggle', '켜고 끄기', '스위치를 껐다가 다시 켭니다'],
        ['run', '지금 실행', '재생 버튼으로 한 번 실행하면 로그에 새 줄이 붙습니다'],
        ['schedule', '일정 고치기', '일정을 눌러 9시를 8시로 바꾸고 저장합니다'],
        ['move', '내 작업으로 옮기기', '그 외 탭의 카드를 우클릭해 옮깁니다'],
        ['appear', '새 작업이 저절로 나타나기', '앱 밖에서 등록한 작업이 새 폴더로 나타납니다']]
    },
    captions: {
      en: { see: 'See every job at a glance', toggle: 'Turn jobs on and off', run: 'Run a job right now', schedule: 'Change the schedule', move: 'Bring a job into My jobs', appear: 'New jobs show up on their own' },
      ko: { see: '작업 한눈에 보기', toggle: '켜고 끄기', run: '지금 실행', schedule: '일정 고치기', move: '내 작업으로 옮기기', appear: '새 작업이 저절로 나타나기' }
    },
    keyLabels: {
      en: { click: 'Click', rclick: 'Right-click', bs: '⌫' },
      ko: { click: '클릭', rclick: '우클릭', bs: '⌫' }
    },
    build: function (S, H) {
      var q = function (s) { return H.job(s, 'com.example.blog.publish'); };
      var N = function (s) { return H.job(s, 'com.example.notes.backup'); };
      var tick = function (s) { s.hov = ''; };
      // 장면 1: 한눈에 보기
      S('see', 1600, 'see', '', null, 'rest');
      S('see', 1700, 'see', 'click', function (s) { s.sel = 'com.example.mail.sync'; }, ['row', 'com.example.mail.sync'], true);
      S('see', 1700, 'see', 'click', function (s) { s.sel = 'com.example.notes.backup'; }, ['row', 'com.example.notes.backup'], true);
      // 장면 2: 켜고 끄기
      S('toggle', 900, 'toggle', 'click', function (s) { N(s).enabled = false; s.toast = '끄기 완료'; s.hov = 'bSw'; }, 'bSw', true);
      S('toggle', 1300, 'toggle', '', null, null);
      S('toggle', 900, 'toggle', 'click', function (s) { N(s).enabled = true; s.toast = '켜기 완료'; s.hov = 'bSw'; }, 'bSw', true);
      S('toggle', 1400, 'toggle', '', null, null);
      // 장면 3: 지금 실행
      S('run', 1100, 'run', 'click', function (s) { s.toast = ''; tick(s); s.sel = 'com.example.blog.publish'; }, ['row', 'com.example.blog.publish'], true);
      S('run', 900, 'run', 'click', function (s) {
        var j = q(s); j.status = 'running'; j.pid = 5821; s.toast = '실행 시작'; s.hov = 'bRun';
        j.logs.push(['2026-11-28 09:41:07', '', H.tr({ en: 'Started: publish next post', ko: '시작: 다음 글 발행' })], ['2026-11-28 09:41:08', '', H.tr({ en: 'Checking drafts folder', ko: '초안 폴더 확인' })]);
      }, 'bRun', true);
      S('run', 1700, 'run', '', null, null);
      S('run', 1500, 'run', '', function (s) {
        var j = q(s); j.status = 'idle'; j.exit = 0; delete j.pid; s.hov = ''; s.toast = '';
        j.logs.push(['2026-11-28 09:41:12', '', H.tr({ en: 'Published "Weekend notes"', ko: '"주말 노트" 발행' })], ['2026-11-28 09:41:12', 'g', H.tr({ en: 'Done', ko: '완료' })]);
      }, 'rest');
      // 장면 4: 일정 고치기
      S('schedule', 1000, 'schedule', 'click', function (s) { s.hov = 'bSched'; s.sheet = { hh: '09', mm: '00', days: [1, 2, 3, 4, 5], focus: 'hh' }; }, 'bSched', true);
      S('schedule', 700, 'schedule', 'bs', function (s) { s.sheet.hh = '0'; s.hov = ''; }, null);
      S('schedule', 500, 'schedule', 'bs', function (s) { s.sheet.hh = ''; }, null);
      S('schedule', 500, 'schedule', '0', function (s) { s.sheet.hh = '0'; }, null);
      S('schedule', 800, 'schedule', '08', function (s) { s.sheet.hh = '08'; }, null);
      S('schedule', 900, 'schedule', 'click', function (s) { s.sheet = null; q(s).time = '08:00'; s.toast = '저장 완료'; }, 'sSave', true);
      S('schedule', 1500, 'schedule', '', null, 'rest');
      // 장면 5: 내 작업으로 옮기기
      S('move', 1000, 'move', 'click', function (s) { s.toast = ''; s.tab = 'others'; s.sel = 'com.example.photos.indexer'; }, 'tab-others', true);
      S('move', 1000, 'move', 'rclick', function (s) { s.ctx = { id: 'com.example.photos.indexer', title: '내 작업으로 옮기기' }; }, ['row', 'com.example.photos.indexer'], true);
      S('move', 1000, 'move', 'click', function (s) {
        s.ctx = null; var j = H.job(s, 'com.example.photos.indexer'); j.mine = true; j.project = 'ExamplePhotos'; s.toast = '이동 완료'; s.sel = 'com.example.updater.agent';
      }, 'cxMove', true);
      S('move', 700, 'move', '', null, 'rest');
      S('move', 1500, 'move', 'click', function (s) { s.toast = ''; s.tab = 'mine'; s.sel = 'com.example.blog.publish'; }, 'tab-mine', true);
      // 장면 6: 새 작업이 나타남 (마우스는 쉰다)
      S('appear', 1400, 'appear', '', null, 'rest');
      S('appear', 2800, 'appear', '', function (s) { s.jobs.push(JSON.parse(JSON.stringify(NEWJOB))); var j = s.jobs[s.jobs.length - 1]; j.desc = H.tr(NEWJOB.desc); }, null);
    },
    newJob: NEWJOB
  };
})();
