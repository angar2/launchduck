#!/bin/bash
# 내보낸 Launchduck.app 이 배포판 조건에 맞는지 대조하는 검사 스크립트 — build-dmg.sh 가 dmg 를 만들기 전에 부른다
#
# 사용: Scripts/verify-app-bundle.sh <Launchduck.app 경로> [기대 버전] [기대 빌드 번호]
#   번들 ID, 샌드박스 꺼짐, Hardened Runtime, 서명 팀, 버전·빌드 번호를 본다.
#   Sparkle(자동 업데이트): 프레임워크가 묶음에 있고, 실행 파일이 연결돼 있고, 이정표 주소·공개 키·자동 확인 설정이 Info.plist 에 있는지 본다.

# 어긋난 항목을 끝까지 훑어 모두 보여줘야 하므로 -e 는 쓰지 않는다.
set -uo pipefail

EXPECT_BUNDLE_ID="com.angar2.launchduck"
EXPECT_TEAM_ID="L7J8SQ9T5F"

APP="${1:-}"
EXPECT_VERSION="${2:-}"
EXPECT_BUILD="${3:-}"
if [ -z "$APP" ]; then
  echo "사용: $0 <Launchduck.app 경로> [기대 버전] [기대 빌드 번호]" >&2
  exit 64
fi
INFO="${APP}/Contents/Info.plist"
if [ ! -f "$INFO" ]; then
  echo "✗ 앱 묶음을 찾지 못했습니다: ${APP}" >&2
  exit 1
fi

FAILURES=0
ok() { echo "  ✓ $1"; }
ng() { echo "  ✗ $1" >&2; FAILURES=$((FAILURES + 1)); }

plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO" 2>/dev/null; }

echo "앱 묶음 검사 — ${APP}"

BUNDLE_ID=$(plist_value CFBundleIdentifier)
[ "$BUNDLE_ID" = "$EXPECT_BUNDLE_ID" ] && ok "번들 ID ${BUNDLE_ID}" || ng "번들 ID가 다름: ${BUNDLE_ID:-없음} (기대 ${EXPECT_BUNDLE_ID})"

VERSION=$(plist_value CFBundleShortVersionString)
BUILD=$(plist_value CFBundleVersion)
if [ -n "$EXPECT_VERSION" ]; then
  [ "$VERSION" = "$EXPECT_VERSION" ] && ok "버전 ${VERSION}" || ng "버전이 다름: ${VERSION:-없음} (기대 ${EXPECT_VERSION})"
else
  [ -n "$VERSION" ] && ok "버전 ${VERSION}" || ng "버전 없음"
fi
if [ -n "$EXPECT_BUILD" ]; then
  [ "$BUILD" = "$EXPECT_BUILD" ] && ok "빌드 번호 ${BUILD}" || ng "빌드 번호가 다름: ${BUILD:-없음} (기대 ${EXPECT_BUILD})"
else
  [ -n "$BUILD" ] && ok "빌드 번호 ${BUILD}" || ng "빌드 번호 없음"
fi

# 샌드박스가 켜져 있으면 남의 설정 파일과 launchctl 조작이 막힌다. 권한 항목에 app-sandbox 가 없어야 한다.
ENTITLEMENTS=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null || true)
if grep -q "com.apple.security.app-sandbox" <<<"$ENTITLEMENTS"; then
  ng "App Sandbox 권한이 켜져 있음 (launchctl 조작이 막힌다)"
else
  ok "App Sandbox 꺼짐"
fi

SIGN_INFO=$(codesign -dv "$APP" 2>&1 || true)
TEAM=$(awk -F= '/^TeamIdentifier=/ { print $2 }' <<<"$SIGN_INFO")
[ "$TEAM" = "$EXPECT_TEAM_ID" ] && ok "서명 팀 ${TEAM}" || ng "서명 팀이 다름: ${TEAM:-없음} (기대 ${EXPECT_TEAM_ID})"
grep -q "flags=.*runtime" <<<"$SIGN_INFO" && ok "Hardened Runtime 켜짐" || ng "Hardened Runtime 꺼짐 (공증 불가)"
grep -q "Timestamp=" <<<"$SIGN_INFO" && ok "보안 타임스탬프 있음" || ng "보안 타임스탬프 없음 (공증 불가)"

# ── 오픈소스 고지 ─────────────────────────────────────
# Sparkle(MIT)은 저작권 고지를 모든 배포본에 넣도록 요구한다. 앱 묶음 Resources 에 고지 파일이 있어야 한다.
NOTICES="${APP}/Contents/Resources/THIRD_PARTY_NOTICES.md"
if [ -f "$NOTICES" ] && grep -q "Andy Matuschak" "$NOTICES"; then
  ok "오픈소스 고지(THIRD_PARTY_NOTICES.md)가 묶음 Resources 에 있음"
else
  ng "오픈소스 고지(Contents/Resources/THIRD_PARTY_NOTICES.md)가 없거나 Sparkle 저작권 문구가 없음"
fi

# ── Sparkle ──────────────────────────────────────────
# 프레임워크가 빠지면 앱이 아예 못 뜨고, 설정 키가 빠지면 업데이트 확인이 조용히 실패한다. 배포 전에 막는다.
[ -d "${APP}/Contents/Frameworks/Sparkle.framework" ] && ok "Sparkle 프레임워크가 묶음에 있음" || ng "Sparkle 프레임워크가 묶음에 없음"
LINKS=$(otool -L "${APP}/Contents/MacOS/Launchduck" 2>/dev/null || true)
grep -q "Sparkle.framework" <<<"$LINKS" && ok "실행 파일이 Sparkle 에 연결됨" || ng "실행 파일이 Sparkle 에 연결되지 않음"

FEED_URL=$(plist_value SUFeedURL)
case "$FEED_URL" in
  https://*) ok "이정표 주소 ${FEED_URL}" ;;
  *) ng "이정표 주소가 https 가 아님: ${FEED_URL:-없음}" ;;
esac
PUB_KEY=$(plist_value SUPublicEDKey)
# EdDSA 공개 키는 32바이트를 base64 로 쓴 44글자다.
if [ "$(printf '%s' "$PUB_KEY" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" = "32" ]; then
  ok "공개 키(SUPublicEDKey) 있음"
else
  ng "공개 키(SUPublicEDKey)가 없거나 형식이 다름: ${PUB_KEY:-없음}"
fi
[ "$(plist_value SUEnableAutomaticChecks)" = "true" ] && ok "자동 확인 켜짐" || ng "자동 확인(SUEnableAutomaticChecks)이 켜져 있지 않음"
INTERVAL=$(plist_value SUScheduledCheckInterval)
[ "$INTERVAL" = "86400" ] && ok "확인 주기 24시간" || ng "확인 주기가 24시간이 아님: ${INTERVAL:-없음}"

echo ""
if [ "$FAILURES" -eq 0 ]; then
  echo "✓ 앱 묶음 검사 통과"
  exit 0
fi
echo "✗ 앱 묶음 검사 실패 — 어긋난 항목 ${FAILURES}개" >&2
exit 1
