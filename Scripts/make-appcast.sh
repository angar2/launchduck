#!/bin/bash
# 만든 dmg 에 Sparkle EdDSA 서명을 붙여 appcast.xml(업데이트 이정표)에 새 항목을 더하는 스크립트
#   build-dmg.sh 가 공증·티켓 부착까지 끝낸 dmg 를 받아, 서명 → 항목 추가 → 서명 검사까지 한다.
#
# 사용:
#   Scripts/make-appcast.sh --dmg <dmg 경로> [--notes <릴리스 노트.md>] [--appcast <appcast.xml>]
#                           [--download-url <dmg 내려받기 주소>] [--out <산출물 폴더>]
#
#   --dmg           서명할 dmg. 버전·빌드 번호·최소 macOS·공개 키는 이 dmg 안의 앱에서 읽는다.
#   --notes         릴리스 노트(마크다운). 업데이트 창에 보인다. 없으면 노트 없이 낸다.
#   --appcast       고칠 이정표 파일. 기본값은 리포 루트의 appcast.xml. 없으면 새로 만든다.
#   --download-url  이정표에 적을 dmg 주소. 기본값은 GitHub 릴리스 주소(https://github.com/angar2/launchduck/releases/download/v<버전>/<파일>).
#                   로컬 시험 때는 http://127.0.0.1:<포트>/<파일> 처럼 덮어쓴다.
#   --ed-key-file   (시험 전용) 키체인 대신 이 파일의 임시 비밀 키로 서명한다. --ed-public-key 와 함께 쓴다.
#   --ed-public-key (시험 전용) 위 임시 키의 공개 키. 앱에 박힌 공개 키와 대조한다.
#   --out           산출물 폴더. build-dmg.sh 와 같은 기본값(LAUNCHDUCK_BUILD_DIR 또는 ~/Library/Developer/Launchduck/build).
#                   Sparkle 서명 도구(Sparkle 패키지 안)가 이 폴더의 SourcePackages 에 있다.
#
# 서명 비밀 키는 이 맥의 로그인 키체인(계정 launchduck)에만 있다. 이 스크립트도 리포도 키 값을 다루지 않는다.

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

KEY_ACCOUNT="launchduck"
REPO="angar2/launchduck"

DMG=""
NOTES=""
APPCAST="${PROJECT_ROOT}/appcast.xml"
DOWNLOAD_URL=""
ED_KEY_FILE=""
ED_PUBLIC_KEY=""
OUT_DIR="${LAUNCHDUCK_BUILD_DIR:-$HOME/Library/Developer/Launchduck/build}"
while [ $# -gt 0 ]; do
  case "$1" in
    --dmg) DMG="${2:?--dmg 값이 없습니다}"; shift 2 ;;
    --notes) NOTES="${2:?--notes 값이 없습니다}"; shift 2 ;;
    --appcast) APPCAST="${2:?--appcast 값이 없습니다}"; shift 2 ;;
    --download-url) DOWNLOAD_URL="${2:?--download-url 값이 없습니다}"; shift 2 ;;
    --ed-key-file) ED_KEY_FILE="${2:?--ed-key-file 값이 없습니다}"; shift 2 ;;
    --ed-public-key) ED_PUBLIC_KEY="${2:?--ed-public-key 값이 없습니다}"; shift 2 ;;
    --out) OUT_DIR="${2:?--out 값이 없습니다}"; shift 2 ;;
    *) echo "✗ 알 수 없는 인자: $1" >&2
       echo "  사용: Scripts/make-appcast.sh --dmg <dmg> [--notes <md>] [--appcast <xml>] [--download-url <주소>] [--out <폴더>]" >&2
       exit 64 ;;
  esac
done
[ -n "$DMG" ] || { echo "✗ --dmg 가 필요합니다" >&2; exit 64; }
if [ -n "$ED_KEY_FILE" ]; then
  [ -f "$ED_KEY_FILE" ] && [ -n "$ED_PUBLIC_KEY" ] || { echo "✗ --ed-key-file 은 존재하는 파일과 --ed-public-key 가 함께 필요합니다" >&2; exit 64; }
fi
[ -f "$DMG" ] || { echo "✗ dmg 를 찾지 못했습니다: $DMG" >&2; exit 1; }
[ -z "$NOTES" ] || [ -f "$NOTES" ] || { echo "✗ 릴리스 노트를 찾지 못했습니다: $NOTES" >&2; exit 1; }
case "$DMG" in
  *-unnotarized.dmg) echo "✗ 공증 전 dmg 는 배포하지 않습니다: $DMG" >&2; exit 1 ;;
esac

# ── 1. Sparkle 서명 도구 찾기 ─────────────────────────────
# build-dmg.sh 가 패키지를 ${OUT_DIR}/SourcePackages 에 받아 둔다. 없으면 여기서 받는다.
SPARKLE_BIN="${SPARKLE_BIN:-${OUT_DIR}/SourcePackages/artifacts/sparkle/Sparkle/bin}"
if [ ! -x "${SPARKLE_BIN}/sign_update" ]; then
  echo "Sparkle 도구를 받는 중..."
  xcodegen generate >/dev/null
  xcodebuild -resolvePackageDependencies -scheme Launchduck \
    -clonedSourcePackagesDirPath "${OUT_DIR}/SourcePackages" >/dev/null
fi
[ -x "${SPARKLE_BIN}/sign_update" ] || { echo "✗ Sparkle 서명 도구를 찾지 못했습니다: ${SPARKLE_BIN}" >&2; exit 1; }

# ── 2. dmg 안의 앱에서 버전·빌드·최소 OS·공개 키 읽기 ───────────
# 읽기 전용·Finder 에 안 보이게 임의 위치에 마운트한다. 끝나면 반드시 해제한다.
MOUNT_DIR=$(mktemp -d /tmp/launchduck-appcast-XXXXXX)
cleanup() { hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true; rmdir "$MOUNT_DIR" 2>/dev/null || true; }
trap cleanup EXIT
hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT_DIR" >/dev/null
APP_INFO="${MOUNT_DIR}/Launchduck.app/Contents/Info.plist"
[ -f "$APP_INFO" ] || { echo "✗ dmg 안에 Launchduck.app 이 없습니다" >&2; exit 1; }
read_info() { plutil -extract "$1" raw "$APP_INFO"; }
VERSION=$(read_info CFBundleShortVersionString)
BUILD_NUM=$(read_info CFBundleVersion)
MIN_OS=$(read_info LSMinimumSystemVersion)
APP_PUB_KEY=$(read_info SUPublicEDKey)
cleanup
trap - EXIT

# ── 3. 서명에 쓸 비밀 키가 앱에 박힌 공개 키와 한 쌍인지 확인 ─────
# 한 쌍이 아니면 이 이정표로 나간 업데이트를 모든 사용자 앱이 거부한다. 서명하기 전에 막는다.
# 서명 도구에 넘길 키 인자. 기본은 키체인 계정이고, 시험 때만 임시 키 파일을 쓴다.
if [ -n "$ED_KEY_FILE" ]; then
  KEY_ARGS=(--ed-key-file "$ED_KEY_FILE")
  SIGNER_PUB_KEY="$ED_PUBLIC_KEY"
else
  KEY_ARGS=(--account "$KEY_ACCOUNT")
  SIGNER_PUB_KEY=$("${SPARKLE_BIN}/generate_keys" --account "$KEY_ACCOUNT" -p 2>/dev/null || true)
fi
if [ "$APP_PUB_KEY" != "$SIGNER_PUB_KEY" ]; then
  echo "✗ 키 불일치 - 앱 공개 키(${APP_PUB_KEY}) ≠ 서명 키의 공개 키(${SIGNER_PUB_KEY:-없음})" >&2
  exit 1
fi

# ── 4. 서명 ──────────────────────────────────────────
# 서명은 배포할 바로 그 파일에 대해 만든다. 한 바이트라도 다르면 앱이 설치를 거부한다.
# staple 이 dmg 내용을 바꾸므로 반드시 staple 뒤에 한다(build-dmg.sh 가 그 순서로 부른다).
SIGN_OUT=$("${SPARKLE_BIN}/sign_update" "${KEY_ARGS[@]}" "$DMG")
SIG_VALUE=$(echo "$SIGN_OUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
[ -n "$SIG_VALUE" ] || { echo "✗ 서명 출력 형식이 예상과 다릅니다: $SIGN_OUT" >&2; exit 1; }
# 검증은 앱에 박힌 공개 키만으로 한다(앱이 하는 검증과 같다). 비밀 키를 한 번 더 읽지 않아 키체인 허용 창도 더 뜨지 않는다.
# macOS 기본 openssl(LibreSSL)은 Ed25519 검증을 못 해서 Homebrew openssl 을 쓴다.
OPENSSL="${OPENSSL:-}"
if [ -z "$OPENSSL" ]; then
  for CAND in /opt/homebrew/bin/openssl /usr/local/bin/openssl; do [ -x "$CAND" ] && OPENSSL="$CAND" && break; done
fi
[ -n "$OPENSSL" ] || { echo "✗ Ed25519 검증용 openssl 을 찾지 못했습니다 - brew install openssl" >&2; exit 1; }
VERIFY_DIR=$(mktemp -d /tmp/launchduck-verify-XXXXXX)
printf '%s' "$APP_PUB_KEY" | base64 -D > "${VERIFY_DIR}/pub.raw"
{ printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; cat "${VERIFY_DIR}/pub.raw"; } > "${VERIFY_DIR}/pub.der"
printf '%s' "$SIG_VALUE" | base64 -D > "${VERIFY_DIR}/sig.bin"
"$OPENSSL" pkeyutl -verify -pubin -keyform DER -inkey "${VERIFY_DIR}/pub.der" -rawin -in "$DMG" -sigfile "${VERIFY_DIR}/sig.bin" >/dev/null 2>&1 \
  || { rm -rf "$VERIFY_DIR"; echo "✗ 만든 서명이 앱의 공개 키로 dmg 에 대해 검증되지 않습니다" >&2; exit 1; }
rm -rf "$VERIFY_DIR"

# ── 5. 이정표 항목 더하기 ────────────────────────────────
DMG_FILE=$(basename "$DMG")
[ -n "$DOWNLOAD_URL" ] || DOWNLOAD_URL="https://github.com/${REPO}/releases/download/v${VERSION}/${DMG_FILE}"
python3 - "$APPCAST" "$VERSION" "$BUILD_NUM" "$MIN_OS" "$SIGN_OUT" "$DOWNLOAD_URL" "$NOTES" "$REPO" <<'PY'
import os, re, sys, email.utils
appcast, version, build, min_os, sign_out, url, notes_path, repo = sys.argv[1:9]

HEADER = f"""<?xml version="1.0" encoding="utf-8"?>
<!--
  Launchduck 버전 이정표 (Sparkle appcast)

  앱이 하루에 한 번 이 파일을 읽어 자기 버전과 대조한다.
  주소: https://raw.githubusercontent.com/{repo}/main/appcast.xml

  손으로 고치지 않는다. Scripts/make-appcast.sh 가 dmg 서명과 함께 항목을 더한다.
  각 항목의 sparkle:edSignature 는 배포자 비밀 키로 만든 서명이며,
  앱은 자신이 내장한 공개 키로 이를 검증한다. 검증에 실패한 파일은 설치하지 않는다.
-->
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Launchduck</title>
    <link>https://raw.githubusercontent.com/{repo}/main/appcast.xml</link>
    <description>Launchduck 업데이트</description>
    <language>ko</language>
  </channel>
</rss>
"""

if not os.path.exists(appcast):
    open(appcast, "w", encoding="utf-8").write(HEADER)
src = open(appcast, encoding="utf-8").read()

if f"<sparkle:shortVersionString>{version}</sparkle:shortVersionString>" in src:
    sys.exit(f"✗ 이정표에 {version} 항목이 이미 있습니다 - 중복 추가를 멈춥니다")
# Sparkle 은 sparkle:version(빌드 번호)이 큰 쪽을 새 버전으로 본다. 기존 항목보다 커야 한다.
existing = [int(n) for n in re.findall(r"<sparkle:version>(\d+)</sparkle:version>", src)]
if existing and int(build) <= max(existing):
    sys.exit(f"✗ 빌드 번호 {build} 가 이정표의 가장 큰 번호 {max(existing)} 보다 크지 않습니다 - 업데이트로 인식되지 않습니다")

if 'edSignature' not in sign_out:
    sys.exit("✗ 서명 출력 형식이 예상과 다릅니다: " + sign_out)

desc = ""
if notes_path:
    text = open(notes_path, encoding="utf-8").read().strip()
    # CDATA 안에서는 ']]>' 만 끊어 주면 마크다운 원문을 그대로 실을 수 있다.
    text = text.replace("]]>", "]]]]><![CDATA[>")
    desc = f'      <description sparkle:format="markdown"><![CDATA[{text}]]></description>\n'

item = f"""    <item>
      <title>{version}</title>
      <pubDate>{email.utils.formatdate(localtime=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{min_os}</sparkle:minimumSystemVersion>
{desc}      <enclosure url="{url}"
                 type="application/octet-stream"
                 {sign_out.strip()} />
    </item>
"""
# 최신 항목이 위로 오게 <language> 바로 뒤에 끼운다.
new, n = re.subn(r"(</language>\n)", lambda m: m.group(1) + item, src, count=1)
if n != 1:
    sys.exit("✗ 이정표에서 <language> 태그를 찾지 못했습니다")
open(appcast, "w", encoding="utf-8").write(new)
PY

# XML 로 읽히는지 확인한다. 깨진 이정표가 올라가면 모든 사용자의 확인이 실패한다.
python3 -c 'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])' "$APPCAST" \
  || { echo "✗ 만든 이정표가 올바른 XML 이 아닙니다: $APPCAST" >&2; exit 1; }

echo "✓ 이정표 항목 추가: ${APPCAST}"
echo "  버전: ${VERSION} (빌드 ${BUILD_NUM}), 최소 macOS ${MIN_OS}"
echo "  dmg 주소: ${DOWNLOAD_URL}"
echo "  서명 검증 통과, 키 쌍 일치"
