#!/bin/sh
# 앱 아이콘 레이어 SVG 원본(오리 부리)을 1024x1024 PNG로 뽑아 Icon Composer 묶음의 레이어로 넣는다.
# 배경(라이트 흰색, 다크 표준 다크)은 Resources/AppIcon.icon/icon.json의 채움이 맡는다.
# 사용: Scripts/render-app-icon.sh   (필요: rsvg-convert, brew install librsvg)
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Design/AppIcon/duck.svg"
ICON="$ROOT/Resources/AppIcon.icon"

command -v rsvg-convert >/dev/null 2>&1 || { echo "rsvg-convert가 없다. brew install librsvg" >&2; exit 1; }

mkdir -p "$ICON/Assets"
rsvg-convert -w 1024 -h 1024 "$SVG" -o "$ICON/Assets/duck.png"
echo "레이어 PNG: $ICON/Assets/duck.png"
