#!/bin/bash
# 릴리스 올리기 - 저장소 만들기(없으면), 태그·main push, GitHub 릴리스에 dmg 올리기, 올라간 주소 검증
#   되돌릴 수 없는 일(공개 저장소·push·릴리스)을 하므로 저장소 주인의 승인을 받은 뒤에만 돌린다. 이 스크립트는 아무것도 묻지 않는다.
#
# 사용: Scripts/publish-release.sh <버전> [--notes <릴리스 노트.md>] [--out <산출물 폴더>]
# 전제:
#   - 지금 브랜치가 main 이고 커밋 안 한 변경이 없다.
#   - Scripts/build-dmg.sh --appcast 로 만든 <산출물 폴더>/Launchduck-<버전>.dmg 가 있고, appcast.xml 에 그 버전 항목이 커밋돼 있다.
#   - gh 로그인이 돼 있다(gh auth status).

set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

REPO="angar2/launchduck"
VERSION="${1:-}"
[ -n "$VERSION" ] || { echo "✗ 버전 인자가 없습니다 - 사용: Scripts/publish-release.sh <버전> [--notes 파일] [--out 폴더]" >&2; exit 64; }
shift
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "✗ 버전 형식이 올바르지 않습니다: $VERSION (예: 0.1.0)" >&2; exit 64; }
NOTES=""
OUT_DIR="${LAUNCHDUCK_BUILD_DIR:-$HOME/Library/Developer/Launchduck/build}"
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) NOTES="${2:?--notes 값이 없습니다}"; shift 2 ;;
    --out) OUT_DIR="${2:?--out 값이 없습니다}"; shift 2 ;;
    *) echo "✗ 알 수 없는 인자: $1" >&2; exit 64 ;;
  esac
done
DMG="${OUT_DIR}/Launchduck-${VERSION}.dmg"
TAG="v${VERSION}"

echo "══ 0. 사전 조건 ══"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "✗ main 브랜치가 아닙니다" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "✗ 커밋하지 않은 변경이 있습니다" >&2; exit 1; }
[ -f "$DMG" ] || { echo "✗ dmg 가 없습니다: $DMG" >&2; exit 1; }
[ -z "$NOTES" ] || [ -f "$NOTES" ] || { echo "✗ 릴리스 노트가 없습니다: $NOTES" >&2; exit 1; }
grep -q "<sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>" appcast.xml \
  || { echo "✗ appcast.xml 에 ${VERSION} 항목이 없습니다 - build-dmg.sh --appcast 를 먼저 돌리고 커밋하세요" >&2; exit 1; }
xcrun stapler validate "$DMG" >/dev/null || { echo "✗ dmg 에 공증 티켓이 붙어 있지 않습니다" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "✗ gh 로그인이 필요합니다" >&2; exit 1; }
echo "  ✓ main · 변경 없음 · dmg · appcast 항목 · 공증 티켓 · gh 로그인"

echo "══ 1. 공개 전 점검 ══"
Scripts/check-public.sh

echo "══ 2. 저장소 ══"
if gh repo view "$REPO" >/dev/null 2>&1; then
  echo "  · 이미 있음: $REPO"
else
  gh repo create "$REPO" --public --description "맥의 launchd 작업을 한 화면에서 보고 켜고 끄고 일정을 고치고 지금 실행하는 가벼운 맥 앱"
  echo "  ✓ 만듦: https://github.com/${REPO} (공개)"
fi
git remote get-url origin >/dev/null 2>&1 || git remote add origin "git@github.com:${REPO}.git"

echo "══ 3. push 와 릴리스 ══"
REMOTE_HAS_MAIN=$(git ls-remote --heads origin main | wc -l | tr -d ' ')
# 저장소가 비어 있으면 main 을 먼저 올려야 태그가 붙을 커밋이 생긴다.
# 이미 main 이 있으면 dmg 가 올라간 뒤에 main(이정표 포함)을 올려, 이정표가 아직 없는 dmg 를 가리키는 순간을 없앤다.
if [ "$REMOTE_HAS_MAIN" = 0 ]; then git push -u origin main; fi
git tag "$TAG"
git push origin "$TAG"
NOTES_ARGS=(--generate-notes)
[ -z "$NOTES" ] || NOTES_ARGS=(--notes-file "$NOTES")
gh release create "$TAG" "$DMG" -R "$REPO" --title "Launchduck ${VERSION}" --verify-tag "${NOTES_ARGS[@]}"
if [ "$REMOTE_HAS_MAIN" != 0 ]; then git push origin main; fi
echo "  ✓ push · 태그 ${TAG} · 릴리스"

echo "══ 4. 올라간 것 검증 ══"
LOCAL_SHA=$(shasum -a 256 "$DMG" | awk '{print $1}')
REMOTE_SHA=$(gh release view "$TAG" -R "$REPO" --json assets --jq '.assets[0].digest' | sed 's/^sha256://')
[ "$LOCAL_SHA" = "$REMOTE_SHA" ] && echo "  ✓ dmg sha256 일치 (${LOCAL_SHA})" || { echo "✗ dmg sha256 불일치 - 로컬 ${LOCAL_SHA} / 원격 ${REMOTE_SHA}" >&2; exit 1; }
DMG_URL="https://github.com/${REPO}/releases/download/${TAG}/Launchduck-${VERSION}.dmg"
CODE=$(curl -sIL -o /dev/null -w '%{http_code}' "$DMG_URL")
[ "$CODE" = 200 ] && echo "  ✓ dmg 내려받기 주소 응답 200" || { echo "✗ dmg 내려받기 주소 응답 ${CODE}: ${DMG_URL}" >&2; exit 1; }
FEED_URL="https://raw.githubusercontent.com/${REPO}/main/appcast.xml"
# raw 주소는 캐시로 수 분 늦을 수 있어 몇 번 다시 본다.
FEED_OK=0
for _ in 1 2 3 4 5 6; do
  if curl -sfL "$FEED_URL" | grep -q "<sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>"; then FEED_OK=1; break; fi
  sleep 10
done
[ "$FEED_OK" = 1 ] && echo "  ✓ 이정표 주소에서 ${VERSION} 항목 확인" || { echo "✗ 이정표 주소에서 ${VERSION} 항목을 못 찾았습니다: ${FEED_URL}" >&2; exit 1; }
echo ""
echo "✓ Launchduck ${VERSION} 게시 완료: https://github.com/${REPO}/releases/tag/${TAG}"
