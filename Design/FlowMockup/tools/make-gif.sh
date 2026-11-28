#!/bin/bash
# 프레임 폴더(00000.png ...)를 GIF로 묶는다.
# 사용: make-gif.sh <프레임 폴더> <출력.gif> [fps=15] [폭=원본]
# 색 띠가 보이면: STATS=full BAYER=3 make-gif.sh ...  (기본 STATS=diff BAYER=5)
# 예:   make-gif.sh frames/en out/demo-en.gif 15
set -euo pipefail
IN="$1"; OUT="$2"; FPS="${3:-15}"; WIDTH="${4:-}"
FFMPEG="${FFMPEG:-$(command -v ffmpeg || echo /opt/homebrew/bin/ffmpeg)}"
[ -x "$FFMPEG" ] || { echo "ffmpeg을 찾지 못했다 (brew install ffmpeg)"; exit 2; }
STATS="${STATS:-diff}"; BAYER="${BAYER:-5}"
SCALE=""; [ -n "$WIDTH" ] && SCALE="scale=${WIDTH}:-1:flags=lanczos,"
mkdir -p "$(dirname "$OUT")"
# 색은 프레임 사이 변화 위주로 256색 팔레트를 만들고, 바뀐 사각형만 다시 그린다(용량 절약)
"$FFMPEG" -v error -y -framerate "$FPS" -i "$IN/%05d.png" \
  -vf "${SCALE}split[a][b];[a]palettegen=stats_mode=${STATS}:max_colors=256[p];[b][p]paletteuse=dither=bayer:bayer_scale=${BAYER}:diff_mode=rectangle" \
  -loop 0 "$OUT"
ls -lh "$OUT" | awk '{print "GIF " $5 " → " $NF}'
