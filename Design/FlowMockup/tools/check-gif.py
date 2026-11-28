#!/usr/bin/env python3
"""GIF 파일 점검: 크기, 프레임 수, 전체 길이, 프레임 간격, 반복 설정, 용량.
사용: check-gif.py <a.gif> [b.gif ...]
문제가 있으면 종료 코드 1.
"""
import os
import sys

from PIL import Image

bad = False
for path in sys.argv[1:]:
    im = Image.open(path)
    n, total, delays = 0, 0, set()
    try:
        while True:
            d = im.info.get('duration', 0)
            total += d
            delays.add(d)
            n += 1
            im.seek(im.tell() + 1)
    except EOFError:
        pass
    loop = im.info.get('loop')
    mb = os.path.getsize(path) / 1024 / 1024
    problems = []
    if loop != 0:
        problems.append('무한 반복이 아니다 (loop=%s)' % loop)
    if min(delays) < 20:
        problems.append('프레임 간격 20ms 미만이 있다. 브라우저가 100ms로 늘려 느리게 재생한다')
    if mb > 10:
        problems.append('10MB를 넘는다. 폭이나 fps를 낮춘다')
    print('%s  %dx%d  프레임 %d  %.1f초  간격 %s ms  반복 %s  %.1fMB' % (path, im.size[0], im.size[1], n, total / 1000, sorted(delays), 'loop=%s' % loop, mb))
    for p in problems:
        print('  문제: ' + p)
    bad = bad or bool(problems)
sys.exit(1 if bad else 0)
