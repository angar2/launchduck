#!/bin/bash
# Launchduck .dmg 배포 산출물 빌드 스크립트
#   Release 빌드 → .app 추출(Developer ID 서명) → .dmg 패키징·서명 → 공증 → 티켓 부착 → 검사
#
# 사용:
#   Scripts/build-dmg.sh [--version <x.y.z>] [--build <번호>] [--out <폴더>] [--skip-notarize]
#                        [--appcast [--notes <릴리스 노트.md>]]
#
#   --version         앱 버전(CFBundleShortVersionString). 기본값은 project.yml 의 MARKETING_VERSION.
#   --build           빌드 번호(CFBundleVersion). 기본값은 git 커밋 수(누적 단조 증가).
#   --out             산출물 폴더. 기본값은 환경변수 LAUNCHDUCK_BUILD_DIR, 없으면 ~/Library/Developer/Launchduck/build.
#                     리포 밖이라 git 에 들어가지 않고, 워크트리를 지워도 dmg 가 남는다.
#   --skip-notarize   공증·티켓 부착을 건너뛴다. 서명까지만 시험할 때 쓴다.
#                     결과 파일 이름에 -unnotarized 가 붙어 배포본과 섞이지 않는다.
#   --appcast         dmg 가 다 만들어진 뒤 Scripts/make-appcast.sh 를 이어 돌려 appcast.xml 에 이번 버전 항목을 더한다
#                     (Sparkle 서명 포함). 리포의 appcast.xml 이 바뀌므로 배포할 때만 쓴다. --skip-notarize 와는 함께 못 쓴다.
#   --notes           --appcast 와 함께 쓴다. 업데이트 창에 보일 릴리스 노트(마크다운 파일).
#
# 서명·공증 자격은 이 맥의 로그인 키체인에 있다. 암호·토큰은 스크립트·리포에 두지 않는다.
# 공증 프로필(키체인에 저장해 둔 이름)의 이름도 리포에 적지 않는다. 환경변수 NOTARY_PROFILE 로 주거나,
# 리포에 올라가지 않는 로컬 설정 파일 .launchduck-local/notary-profile 의 첫 줄에 적어 둔다(.gitignore 대상).
# 워크트리에서 돌릴 때는 워크트리의 같은 파일을 먼저 보고, 없으면 본진 폴더의 같은 파일을 본다.

# 한 줄이라도 실패하면 즉시 중단 (-e) / 미정의 변수 사용 차단 (-u) / 파이프 중간 실패 전파 (-o pipefail)
# 안 박으면 중간 명령 실패해도 다음 명령이 계속 실행돼 *반쪽짜리 dmg* 가 나옴
set -euo pipefail

# ── 0. 인자와 사전 조건 ───────────────────────────────────
# 스크립트가 어느 위치에서 호출되든 프로젝트 루트 기준으로 동작하도록 cd
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

VERSION=""
BUILD_NUMBER=""
OUT_DIR="${LAUNCHDUCK_BUILD_DIR:-$HOME/Library/Developer/Launchduck/build}"
SKIP_NOTARIZE=0
MAKE_APPCAST=0
NOTES_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:?--version 값이 없습니다}"; shift 2 ;;
    --build) BUILD_NUMBER="${2:?--build 값이 없습니다}"; shift 2 ;;
    --out) OUT_DIR="${2:?--out 값이 없습니다}"; shift 2 ;;
    --skip-notarize) SKIP_NOTARIZE=1; shift ;;
    --appcast) MAKE_APPCAST=1; shift ;;
    --notes) NOTES_FILE="${2:?--notes 값이 없습니다}"; shift 2 ;;
    *) echo "✗ 알 수 없는 인자: $1" >&2; echo "  사용: Scripts/build-dmg.sh [--version x.y.z] [--build N] [--out 폴더] [--skip-notarize] [--appcast [--notes 파일]]" >&2; exit 64 ;;
  esac
done
if [ "$MAKE_APPCAST" = 1 ] && [ "$SKIP_NOTARIZE" = 1 ]; then
  echo "✗ --appcast 는 --skip-notarize 와 함께 쓸 수 없습니다 (공증 전 dmg 는 배포하지 않습니다)" >&2
  exit 64
fi
if [ -n "$NOTES_FILE" ] && [ "$MAKE_APPCAST" = 0 ]; then
  echo "✗ --notes 는 --appcast 와 함께 써야 합니다" >&2
  exit 64
fi
if [ -n "$NOTES_FILE" ] && [ ! -f "$NOTES_FILE" ]; then
  echo "✗ 릴리스 노트를 찾지 못했습니다: $NOTES_FILE" >&2
  exit 1
fi

# 버전 기본값 = project.yml 의 MARKETING_VERSION (버전을 적는 곳은 그 한 줄뿐이다)
if [ -z "$VERSION" ]; then
  VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\} *$/\1/p' project.yml | head -n 1)
fi
if [ -z "$VERSION" ]; then
  echo "✗ 버전을 정하지 못했습니다. --version 으로 주거나 project.yml 에 MARKETING_VERSION 을 두세요." >&2
  exit 1
fi
# 빌드 번호 기본값 = git 커밋 수. 마케팅 버전과 무관하게 릴리스 시점마다 늘어난다.
if [ -z "$BUILD_NUMBER" ]; then
  BUILD_NUMBER=$(git rev-list --count HEAD)
fi
# 파일 이름과 명령 인자에 그대로 들어가므로 모양을 제한한다.
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}([-.][0-9A-Za-z.]+)?$ ]]; then
  echo "✗ 버전 형식이 올바르지 않습니다: ${VERSION} (예: 1.0.0)" >&2
  exit 64
fi
if ! [[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "✗ 빌드 번호는 숫자여야 합니다: ${BUILD_NUMBER}" >&2
  exit 64
fi

APP_NAME="Launchduck"
SCHEME="Launchduck"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
if [ "$SKIP_NOTARIZE" = 1 ]; then
  DMG_NAME="${APP_NAME}-${VERSION}-unnotarized.dmg"
fi

# Developer ID 서명·공증 자격
#   SIGN_IDENTITY  = dmg 서명에 쓰는 인증서 이름 (앱 서명은 project.yml Release 구성 + ExportOptions.plist 가 맡는다)
#                    인증서 이름에는 개인 이름이 들어 있어 리포에 적지 않고, 팀 ID 로 키체인에서 찾는다.
#   NOTARY_PROFILE = xcrun notarytool store-credentials 로 저장해 둔 키체인 프로필 이름. 리포에 적지 않고 환경변수 또는 로컬 설정 파일에서 읽는다.
TEAM_ID="L7J8SQ9T5F"
SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n "s/.*\"\(Developer ID Application: .* (${TEAM_ID})\)\".*/\1/p" | head -n 1)
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [ -z "$NOTARY_PROFILE" ]; then
  MAIN_ROOT="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
  for LOCAL_DIR in "${PROJECT_ROOT}/.launchduck-local" "${MAIN_ROOT}/.launchduck-local"; do
    if [ -f "${LOCAL_DIR}/notary-profile" ]; then
      NOTARY_PROFILE=$(head -n 1 "${LOCAL_DIR}/notary-profile" | tr -d '[:space:]')
      break
    fi
  done
fi

# 아카이브(수 분)를 돌리기 전에 서명·공증 자격부터 확인한다. 없으면 끝까지 가서야 실패한다.
if [ -z "$SIGN_IDENTITY" ]; then
  echo "✗ 서명 인증서가 키체인에 없습니다: Developer ID Application (팀 ${TEAM_ID})" >&2
  echo "  키체인 접근에서 Developer ID Application 인증서(.p12)를 로그인 키체인으로 가져온 뒤 다시 실행하세요." >&2
  exit 1
fi
if [ "$SKIP_NOTARIZE" = 0 ]; then
  if [ -z "$NOTARY_PROFILE" ]; then
    echo "✗ 공증 프로필 이름이 정해지지 않았습니다." >&2
    echo "  환경변수로 주거나:  NOTARY_PROFILE=<프로필 이름> Scripts/build-dmg.sh ..." >&2
    echo "  로컬 설정 파일에 적어 두세요(리포에 올라가지 않음):  mkdir -p .launchduck-local && echo '<프로필 이름>' > .launchduck-local/notary-profile" >&2
    echo "  프로필이 아직 없으면 먼저 저장하세요:  xcrun notarytool store-credentials \"<프로필 이름>\"" >&2
    exit 1
  fi
  if ! NOTARY_CHECK=$(xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" 2>&1); then
    echo "✗ 공증 프로필을 쓸 수 없습니다: ${NOTARY_PROFILE}" >&2
    echo "$NOTARY_CHECK" | sed 's/^/    /' >&2
    echo "  프로필이 없으면: xcrun notarytool store-credentials \"${NOTARY_PROFILE}\" 로 다시 저장하세요." >&2
    echo "  계약 오류(403)면: developer.apple.com 계정의 Agreements 에서 새 계약에 동의하세요." >&2
    exit 1
  fi
fi

# 같은 이름의 볼륨이 이미 마운트돼 있으면 Finder 가 창 설정(.DS_Store)을 *조용히* 기록하지 않는다(실측).
# 새 이미지는 /Volumes/Launchduck 2 같은 다른 경로에 붙지만, Finder 는 이름으로 볼륨을 식별해 먼저 붙어 있는
# 읽기전용 볼륨 쪽을 보고 쓰기를 포기한다. 결과는 "빌드는 성공, 창은 예전 모양" 이다.
# 아카이브(수 분)를 돌리기 전에 여기서 끊는다. 사용자가 열어둔 볼륨을 임의로 꺼내지 않고 안내만 한다.
MOUNTED_CONFLICTS=$(ls -1 /Volumes 2>/dev/null | grep -E "^${APP_NAME}( [0-9]+)?$" || true)
if [ -n "$MOUNTED_CONFLICTS" ]; then
  echo "✗ 같은 이름의 볼륨이 이미 마운트돼 있습니다 — 이 상태로는 설치 창 설정이 기록되지 않습니다." >&2
  echo "$MOUNTED_CONFLICTS" | sed 's|^|    /Volumes/|' >&2
  echo "  아래 명령으로 꺼낸 뒤 다시 실행하세요:" >&2
  echo "$MOUNTED_CONFLICTS" | sed "s|.*|    hdiutil detach '/Volumes/&'|" >&2
  exit 1
fi

# ── 1. 이전 산출물 정리 ───────────────────────────────────
# 중간 산출물(아카이브·내보내기·DerivedData)은 매번 새로 만든다 = 멱등 빌드 보장
# (이전 빌드 캐시가 새 빌드에 섞이는 버그 차단). 이미 완성된 다른 버전 dmg 는 지우지 않는다.
mkdir -p "$OUT_DIR"
rm -rf "${OUT_DIR}/archive" "${OUT_DIR}/export" "${OUT_DIR}/DerivedData" "${OUT_DIR}/${DMG_NAME}"

# ── 2. Xcode 프로젝트 생성 → Release 아카이브 ──────────────
# *.xcodeproj 는 git 에 없고 project.yml 에서 만든다.
xcodegen generate

# xcodebuild archive = Release 구성으로 빌드 + 배포용 .xcarchive 번들 생성
#   -configuration  = Release (project.yml 에서 Developer ID 서명 + Hardened Runtime)
#   -derivedDataPath= 중간 빌드물도 리포 밖에 둔다
#   MARKETING_VERSION·CURRENT_PROJECT_VERSION = 명령줄 덮어쓰기. project.yml 기본값 대신 이번 릴리스 값을 박는다
xcodebuild \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "${OUT_DIR}/DerivedData" \
  -clonedSourcePackagesDirPath "${OUT_DIR}/SourcePackages" \
  -archivePath "${OUT_DIR}/archive/${APP_NAME}.xcarchive" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  archive

# ── 3. .xcarchive → .app 추출 ────────────────────────────
# exportArchive = .xcarchive 안 .app 번들을 export 폴더로 꺼냄.
# .xcarchive 는 디버그 심볼·메타데이터까지 포함한 번들이라 dmg 안에는 .app 만 들어가야 한다.
#   -exportOptionsPlist = method=developer-id. Developer ID 인증서 + Hardened Runtime + 보안 타임스탬프로 서명한다.
xcodebuild \
  -exportArchive \
  -archivePath "${OUT_DIR}/archive/${APP_NAME}.xcarchive" \
  -exportPath "${OUT_DIR}/export" \
  -exportOptionsPlist ExportOptions.plist

# 묶음 검사 — 번들 ID·샌드박스 꺼짐·Hardened Runtime·팀·버전·빌드 번호가 의도대로인지
Scripts/verify-app-bundle.sh "${OUT_DIR}/export/${APP_NAME}.app" "$VERSION" "$BUILD_NUMBER"

# ── 4. .app → .dmg 패키징 ────────────────────────────────

# 작업 폴더를 산출물 폴더가 아니라 중립 임시 경로에 둔다.
#   Finder 가 기록하는 .DS_Store 의 배경 이미지 alias 에는 *임시 dmg 를 만든 경로*가 함께 박히고,
#   그 dmg 는 그대로 배포된다. 사용자 폴더 안에서 만들면 빌드 머신의 사용자 이름·폴더 구조가 공개 산출물에 남는다.
WORK_DIR=$(mktemp -d /tmp/launchduck-dmg-XXXXXX)
TEMP_DMG="${WORK_DIR}/temp.dmg"

# 4-1. 임시 read-write .dmg 생성 (마운트 후 내용 수정 가능한 형태)
#   -size       = 여유 공간 (앱 + 심볼릭 링크 + 배경/볼륨 아이콘 들어갈 만큼)
#   -volname    = 마운트 시 Finder 에 표시되는 볼륨 이름
#   -srcfolder  = .dmg 안에 들어갈 폴더 (앱 번들)
#   -format UDRW= read-write 형식 (다음 단계에서 구성 파일 추가 위해 필요)
hdiutil create \
  -size 100m \
  -volname "$APP_NAME" \
  -srcfolder "${OUT_DIR}/export/${APP_NAME}.app" \
  -ov \
  -format UDRW \
  "$TEMP_DMG"

# 4-2. 설치 창 구성 재료 준비 (배경 이미지 + 볼륨 아이콘)
swift Scripts/make-dmg-background.swift "${WORK_DIR}/background"

#   볼륨 아이콘 = 앱 아이콘. 원본은 Icon Composer 파일(AppIcon.icon) 하나이고 크기별 PNG 는 저장소에 두지 않는다.
#   Xcode 에 함께 들어 있는 ictool 로 기본(라이트) 모습을 크기별로 렌더해 .iconset 을 만든다.
#   ictool 렌더는 둥근 사각형이 캔버스를 꽉 채운다. macOS 아이콘 규격(1024 캔버스에 824 본체)대로
#   본체를 줄여 렌더한 뒤 투명 여백을 둘러야 Finder 에서 다른 아이콘과 같은 크기로 보인다.
#   본체 크기는 여백이 좌우 같게 짝수 차이로 맞춘다.
ICTOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
if [ ! -x "$ICTOOL" ]; then
  echo "✗ ictool 을 찾지 못했습니다 — Xcode 26 이상이 필요합니다: $ICTOOL" >&2
  exit 1
fi
ICONSET_DIR="${WORK_DIR}/${APP_NAME}.iconset"
mkdir -p "$ICONSET_DIR"
for BASE in 16 32 128 256 512; do
  for SCALE in 1 2; do
    PX=$((BASE * SCALE))
    BODY=$(( (PX * 824 / 1024 + 1) / 2 * 2 ))
    NAME="icon_${BASE}x${BASE}"
    [ "$SCALE" = 2 ] && NAME="${NAME}@2x"
    "$ICTOOL" Resources/AppIcon.icon --export-image --output-file "${ICONSET_DIR}/${NAME}.png" \
      --platform macOS --rendition Default --width "$BODY" --height "$BODY" --scale 1 >/dev/null
    sips -p "$PX" "$PX" "${ICONSET_DIR}/${NAME}.png" >/dev/null
  done
done
iconutil -c icns "$ICONSET_DIR" -o "${WORK_DIR}/VolumeIcon.icns"

# 4-3. 임시 .dmg 마운트 → 구성 파일 배치
#   마운트 지점을 /Volumes/<앱이름> 으로 *고정* 하면, 같은 이름 dmg 가 이미 그 자리에 붙어 있을 때
#   새 이미지가 겹쳐 마운트되고 detach 가 엉뚱한 디스크를 지목해 실패한다(실측).
#   → 지점을 지정하지 않고 hdiutil 이 정해준 곳을 그대로 받아 쓴다. detach 는 경로가 아니라 디바이스로 지목한다.
#   /Volumes 밖(임시 폴더 등)에 마운트하면 Finder 가 .DS_Store 를 아예 기록하지 않는다 — 지정 금지.
#   -nobrowse   = 빌드 중 Finder 사이드바·바탕화면에 볼륨이 뜨지 않게
#   -noautoopen = 마운트 직후 Finder 창이 저절로 뜨지 않게 (창은 아래에서 우리가 직접 연다)
ATTACH_OUTPUT=$(hdiutil attach "$TEMP_DMG" -nobrowse -noautoopen)
DEV=$(echo "$ATTACH_OUTPUT" | awk '/GUID_partition_scheme/ { print $1; exit }')
MOUNT_POINT=$(echo "$ATTACH_OUTPUT" | awk -F'\t' '/\/Volumes\// { print $NF; exit }')
# attach 는 성공했는데 디바이스를 못 뽑으면 이후 detach 가 조용히 빗나간다 → 즉시 중단
if [ -z "$DEV" ] || [ -z "$MOUNT_POINT" ]; then
  echo "✗ dmg 마운트 결과를 해석하지 못했습니다 (hdiutil attach 출력 형식 확인 필요)" >&2
  echo "$ATTACH_OUTPUT" >&2
  exit 1
fi

#   Applications 심볼릭 링크 = "앱을 Applications 로 끌어다 놓는" 설치 방식의 대상 (macOS 배포 관행)
ln -s /Applications "$MOUNT_POINT/Applications"

#   배경 폴더를 *일부러 다른 이름*(.bgsrc)으로 두고 Finder 작업 후 .background 로 되돌린다.
#   Finder 는 창 설정을 기록할 때 그 시점에 볼륨에 있던 항목마다 아이콘 좌표를 함께 적는데,
#   숨김 파일 표시를 켠 사용자 화면에서는 *좌표가 적힌 숨김 항목만* 그려진다.
#   그대로 두면 배경 폴더가 창 좌상단에 아이콘으로 뜬다(실측). 이름을 바꾸면 좌표는 존재하지 않는
#   이름(.bgsrc)에 남고 실제 폴더에는 좌표가 없어 그려지지 않는다 — 배경 참조는 그대로 유효하다.
mkdir "$MOUNT_POINT/.bgsrc"
cp "${WORK_DIR}/background/background.png" "$MOUNT_POINT/.bgsrc/"

# 4-4. Finder 에 창 모양 지시 → 볼륨 루트에 .DS_Store 생성
#   창 크기·아이콘 크기·아이콘 좌표·배경 이미지는 Finder 만 기록할 수 있다(공개 도구들도 동일한 방식).
#   좌표는 좌상단 원점이며 Scripts/make-dmg-background.swift 의 값과 한 쌍이다 — 한쪽만 바꾸면 화살표가 어긋난다.
osascript - "$MOUNT_POINT" "$MOUNT_POINT/.bgsrc/background.png" <<'APPLESCRIPT'
on run argv
  tell application "Finder"
    set volFolder to POSIX file (item 1 of argv) as alias
    open volFolder
    set win to container window of volFolder
    set current view of win to icon view
    set toolbar visible of win to false
    set statusbar visible of win to false
    -- {왼쪽, 위, 오른쪽, 아래} = 654×444 창
    set the bounds of win to {100, 100, 754, 544}
    set opts to the icon view options of win
    set arrangement of opts to not arranged
    set icon size of opts to 140
    set text size of opts to 12
    set label position of opts to bottom
    set shows item info of opts to false
    set background picture of opts to (POSIX file (item 2 of argv) as alias)
    set position of item "Launchduck.app" of win to {197, 195}
    set position of item "Applications" of win to {473, 195}
    update volFolder without registering applications
    delay 2
    close win
  end tell
end run
APPLESCRIPT

#   Finder 자동화 권한이 없으면 위 스크립트는 *에러 없이 무시* 된다 → .DS_Store 자체가 안 생긴다.
#   여기서 잡지 않으면 "빌드 성공 + 예전 모양" dmg 가 그대로 배포된다.
if [ ! -f "$MOUNT_POINT/.DS_Store" ]; then
  echo "✗ 창 설정(.DS_Store)이 기록되지 않았습니다." >&2
  echo "  시스템 설정 > 개인정보 보호 및 보안 > 자동화 에서 이 터미널의 Finder 제어를 허용한 뒤 다시 실행하세요." >&2
  hdiutil detach "$DEV" >/dev/null 2>&1 || hdiutil detach "$DEV" -force >/dev/null 2>&1 || true
  exit 1
fi

# 4-5. 배경 폴더 이름 되돌리기 — Finder 가 적어둔 좌표를 실제 폴더에서 떼어낸다 (4-3 주석 참조)
mv "$MOUNT_POINT/.bgsrc" "$MOUNT_POINT/.background"

# 4-6. 볼륨 아이콘 — 반드시 Finder 단계 *뒤* 여야 한다
#   Finder 는 창 설정을 기록하면서 볼륨 루트를 다시 쓰는데, 이때 미리 넣어둔 .VolumeIcon.icns 를 지우고
#   커스텀 아이콘 플래그도 되돌린다(실측). 앞에 두면 파일째 사라져 기본 디스크 아이콘으로 뜬다.
#   플래그가 없으면 .VolumeIcon.icns 가 있어도 아이콘이 바뀌지 않으므로 둘은 한 쌍이다.
cp "${WORK_DIR}/VolumeIcon.icns" "$MOUNT_POINT/.VolumeIcon.icns"
SetFile -a C "$MOUNT_POINT"

# Spotlight indexing / Finder 자동 열기 등으로 detach 실패 가능 → 잠시 대기 후 해제.
#   -force 를 *먼저* 쓰지 않는다. 강제 해제는 /Volumes 에 같은 이름의 빈 유령 볼륨을 남기는데,
#   그러면 다음 빌드에서 이름이 선점돼 Finder 가 창 설정을 기록하지 않는다(실측).
#   정상 해제를 먼저 시도하고, 그래도 안 되면 그때 강제한다.
sync
sleep 2
hdiutil detach "$DEV" || hdiutil detach "$DEV" -force

# 4-7. read-write .dmg → 압축 read-only .dmg 변환
#   -format UDZO = zlib 압축 read-only (배포용 표준 형식 + 파일 크기 감소)
hdiutil convert "$TEMP_DMG" \
  -format UDZO \
  -o "${OUT_DIR}/${DMG_NAME}"

# 임시 작업 폴더 정리 — 최종 산출물만 남김
rm -rf "$WORK_DIR"

# ── 5. dmg 서명 → 공증 → 티켓 부착 ─────────────────────────
# 5-1. dmg 자체 서명. 앱은 3단계에서 서명됐고, 여기서는 그것을 감싼 디스크 이미지에 서명한다.
#   서명이 없는 dmg 는 Gatekeeper 판정에서 출처를 확인할 수 없다.
codesign --sign "$SIGN_IDENTITY" --timestamp "${OUT_DIR}/${DMG_NAME}"

if [ "$SKIP_NOTARIZE" = 1 ]; then
  echo "공증을 건너뜁니다(--skip-notarize). 이 dmg 는 서명만 됐고 배포용이 아닙니다."
  Scripts/verify-dmg.sh "${OUT_DIR}/${DMG_NAME}" --unnotarized --version "$VERSION" --build "$BUILD_NUMBER"
else
  # 5-2. Apple 공증 제출. dmg 하나만 제출하면 안쪽 앱의 해시까지 함께 등록된다.
  #   --wait 는 결과가 나올 때까지 기다린다(보통 수 분). 결과 판정은 종료 코드가 아니라 상태 값으로 한다.
  #   Invalid(검사 불합격)여도 제출 자체는 성공이라 종료 코드만 보면 놓칠 수 있다.
  echo "공증 제출 중, 결과가 나올 때까지 수 분 걸립니다"
  NOTARY_JSON=$(xcrun notarytool submit "${OUT_DIR}/${DMG_NAME}" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait --timeout 30m \
    --output-format json 2>&1) || true
  NOTARY_STATUS=$(echo "$NOTARY_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' 2>/dev/null || true)
  NOTARY_ID=$(echo "$NOTARY_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)
  # 시간 초과는 실패가 아니다. Apple 은 제출본 검사를 계속하므로 dmg 를 다시 만들지 말고 결과를 기다려 이어 간다.
  if [ -z "$NOTARY_STATUS" ] && echo "$NOTARY_JSON" | grep -q "Timeout"; then
    echo "✗ 공증 대기 시간 초과. Apple 은 검사를 계속하고 있습니다 (제출 ID: ${NOTARY_ID})" >&2
    echo "  dmg 를 다시 빌드하지 말고, 아래로 결과를 확인해 Accepted 가 되면 이어서 실행하세요:" >&2
    echo "    xcrun notarytool info ${NOTARY_ID} --keychain-profile ${NOTARY_PROFILE}" >&2
    echo "    xcrun stapler staple \"${OUT_DIR}/${DMG_NAME}\" && Scripts/verify-dmg.sh \"${OUT_DIR}/${DMG_NAME}\" --version ${VERSION} --build ${BUILD_NUMBER}" >&2
    exit 1
  fi
  if [ "$NOTARY_STATUS" != "Accepted" ]; then
    echo "✗ 공증 실패 (상태: ${NOTARY_STATUS:-응답 없음})" >&2
    echo "$NOTARY_JSON" >&2
    # 불합격 사유(어느 파일이 왜 거부됐는지)는 제출 기록 로그에만 있다.
    if [ -n "$NOTARY_ID" ]; then
      xcrun notarytool log "$NOTARY_ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
    fi
    exit 1
  fi
  echo "✓ 공증 통과 (제출 ID: ${NOTARY_ID})"

  # 5-3. 공증 티켓을 dmg 에 부착한다(staple). 부착하지 않으면 사용자 맥이 처음 열 때
  #   Apple 서버에 티켓을 조회해야 하고, 오프라인이면 확인하지 못한다.
  #   부착은 dmg 파일 내용을 바꾸므로 Sparkle EdDSA 서명(--appcast)은 반드시 이 뒤에 만든다.
  xcrun stapler staple "${OUT_DIR}/${DMG_NAME}"

  # ── 6. 산출물 검증 게이트 ───────────────────────────────
  # 창 설정과 서명·공증이 실제로 산출물에 담겼는지 대조. 어긋나면 여기서 빌드가 실패한다.
  Scripts/verify-dmg.sh "${OUT_DIR}/${DMG_NAME}" --version "$VERSION" --build "$BUILD_NUMBER"
fi

# 중간 산출물은 지운다 — 최종 dmg 만 남긴다 (SourcePackages 는 Sparkle 서명 도구가 있어 남긴다)
rm -rf "${OUT_DIR}/archive" "${OUT_DIR}/export" "${OUT_DIR}/DerivedData"

# ── 7. 업데이트 이정표 항목 (--appcast) ─────────────────────
# staple 까지 끝난 최종 dmg 에 Sparkle 서명을 붙이고 appcast.xml 에 항목을 더한다.
if [ "$MAKE_APPCAST" = 1 ]; then
  NOTES_ARGS=()
  [ -z "$NOTES_FILE" ] || NOTES_ARGS=(--notes "$NOTES_FILE")
  Scripts/make-appcast.sh --dmg "${OUT_DIR}/${DMG_NAME}" --out "$OUT_DIR" ${NOTES_ARGS[@]+"${NOTES_ARGS[@]}"}
fi

# ── 완료 ─────────────────────────────────────────────────
echo ""
echo "✓ ${OUT_DIR}/${DMG_NAME}"
echo "  버전: ${VERSION} (build ${BUILD_NUMBER})"
echo "  크기: $(du -h "${OUT_DIR}/${DMG_NAME}" | cut -f1)"
