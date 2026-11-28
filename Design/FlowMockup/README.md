# Launchduck 플로우 목업

README에 넣는 시연 GIF(`docs/screenshots/demo-en.gif`, `demo-ko.gif`)를 만드는 자산이다. 실제 앱을 녹화하지 않고, 앱 화면을 본뜬 HTML 모형 위에서 정해진 시나리오가 자동으로 재생되는 페이지를 프레임 단위로 찍어 GIF로 묶는다.

## 구성

| 경로 | 내용 |
|---|---|
| `ui/launchduck-mock.css` | 화면 모형 스타일. 값은 실제 앱 코드(`Sources/Views`)와 실제 앱 캡처에서 옮겼다 |
| `ui/launchduck-mock.js` | 화면 구조, 그리기, 마우스, 재생 장치. `LDMock.run({ lang, scenario })` 하나로 시작한다 |
| `ui/conti.css` | 콘티 확인 페이지 전용 스타일 |
| `scenarios/demo/scenario.js` | 장면, 자막, 키캡 이름, 예시 작업과 로그, 단계 목록(`build`) |
| `scenarios/demo/en.html`, `ko.html` | 언어판 페이지(GIF를 찍는 대상). `#s12`를 붙이면 12단계에서 멈춘 화면 |
| `scenarios/demo/conti.html` | 재생, 장면 이동, 장면 표, 실물 대조를 보는 확인용 페이지(`?lang=ko`) |
| `reference/app-real.png` | 실제 앱 캡처(같은 예시 작업, 2배 해상도). 대조 기준 |
| `tools/` | 캡처·묶기·점검 스크립트 |

## GIF 만드는 법

필요: Google Chrome, Node 22 이상, ffmpeg, Pillow가 있는 Python3.

```sh
cd Design/FlowMockup
export PATH=/opt/homebrew/bin:$PATH
for L in en ko; do
  node tools/capture.mjs --page scenarios/demo/$L.html --width 800 --height 644 --out /tmp/frames-$L   # 450장, 2분 남짓
  tools/make-gif.sh /tmp/frames-$L ../../docs/screenshots/demo-$L.gif 15
done
python3 tools/check-gif.py ../../docs/screenshots/demo-en.gif
```

## 새 시나리오 만드는 법

`scenarios/<이름>/scenario.js`를 `demo`에서 복사해 `jobs`(예시 작업), `captions`, `build`를 고친다. `build(S, H)` 안에서 `S(장면, 길이ms, 자막키, 키캡, 상태변경함수, 마우스목표, 클릭)`을 부른다.

- 상태 필드: `tab`('mine'|'others'), `sel`(선택한 작업 Label), `jobs`(각 작업의 `enabled`·`status`·`pid`·`time`·`days`·`project`·`mine`·`logs` 등), `sheet`(일정 수정 창 `{hh, mm, days, focus}` 또는 null), `ctx`(우클릭 메뉴 `{id, title}` 또는 null), `toast`(알림 글자), `hov`(마우스가 올라간 요소 `bRun`·`bSw`·`bSched`·`ctxitem`).
- 마우스 목표 이름: `'rest'`, `['row', Label]`, `'tab-mine'`, `'tab-others'`, `'bSw'`(스위치), `'bRun'`(실행 단추), `'bSched'`(일정 글자), `'sSave'`(저장), `'cxMove'`(우클릭 메뉴 항목). 좌표는 적지 않는다.

## 주의

- 작업 이름은 `com.example.*`, 경로는 `/Users/example/...`처럼 가짜만 쓴다. 실제 작업 이름·경로·실명을 넣지 않는다(공개 리포).
- 시간 진행은 `setTimeout`과 CSS 전환·애니메이션만 쓴다. `requestAnimationFrame`, `setInterval`은 가상 시계가 제어하지 못해 쓰지 않는다.
- 시연용으로 실제와 다르게 한 것: 창 764x520(실제 기본 733x453), 왼쪽 목록 폭 330(실제 기본 270). 둘 다 사용자가 끌어 바꿀 수 있는 값이다.
- 실제 캡처 없이 앱 코드의 값만 보고 그린 것: 일정 수정 창, 우클릭 메뉴, 알림.
- 앱 화면 글자는 실제 앱이 한국어뿐이라 두 언어판 모두 한국어다. 자막과 예시 설명, 로그만 언어판마다 다르다.

## 수정 이력

| 날짜 | 변경 사항 |
|---|---|
| 2026-11-28 | 신설. README 데모 GIF 6장면(보기, 켜고 끄기, 지금 실행, 일정 고치기, 내 작업으로 옮기기, 새 작업 나타남) |
| 2026-11-28 | 리포에 없는 내부 문서·작업 도구 이름 참조를 지우고 실제 값의 출처를 앱 코드로 고쳐 적음 |
