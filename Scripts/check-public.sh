#!/bin/bash
# 공개 전 점검 - 저장소를 공개해도 되는지 확인하는 스크립트
#   작업 폴더의 추적 파일(커밋 전 새 파일 포함)과 git 이력 전체(모든 브랜치·태그의 모든 파일 버전, 커밋 메시지, 작성자)에서
#   이 맥 주인의 개인 정보가 있는지 찾는다.
#
# 사용: Scripts/check-public.sh [--extra <찾을 글자>]...
#   --extra  기본 수집 항목에 더해 찾을 글자(예: 한글 이름). 여러 번 쓸 수 있다.
#
# 찾는 것 (개인 문자열은 이 파일에 적지 않고 실행할 때 이 맥에서 모은다 - 점검 도구가 개인 정보를 공개 리포에 올리지 않도록):
#   1. 이 맥의 launchd 작업 이름(~/Library/LaunchAgents 의 Label, 앱 데이터 jobs.json 의 Label)
#   2. 내 컴퓨터 경로(홈 폴더 경로, /Users/<계정>, /Users/<아무 이름> 모양)
#   3. 이메일(커밋 작성자·커미터 포함, GitHub 가려진 주소 users.noreply.github.com 만 허용)과 실명(macOS 계정의 전체 이름, 개발자 인증서 이름 속 이름)
#   4. 비밀 값(개인 키 블록, GitHub·Slack 토큰, .p12 등 인증서 파일)
#   5. 빌드 산출물 폴더(DerivedData/)가 추적되거나 이력에 있는지
#   6. README.md·LICENSE 존재
#   7. 로컬 패턴 파일에 적은 글자·경로(아래)
# 하나라도 걸리면 종료 코드 1이다. 결과는 이 터미널에만 나오며 리포에 기록하지 않는다.
#
# 로컬 패턴 파일: 이 맥의 폴더 구조나 쓰는 도구 이름처럼 리포에 적을 수 없는 패턴은 리포 밖 파일에서 읽는다.
#   위치: 환경변수 CHECK_PUBLIC_LOCAL, 없으면 ~/.config/launchduck/check-public.local
#   형식: 한 줄에 하나. # 으로 시작하는 줄과 빈 줄은 건너뛴다.
#     term: <글자>        파일 내용·이름·커밋 메시지에서 그대로 찾을 글자(예: 내 폴더 경로)
#     path: <정규식>      추적되거나 이력에 있으면 안 되는 파일 경로(예: 내부 작업 폴더)
#   파일이 없으면 경고 한 줄을 내고 위의 일반 패턴만으로 검사한다.

set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --extra) EXTRA+=("${2:?--extra 값이 없습니다}"); shift 2 ;;
    *) echo "✗ 알 수 없는 인자: $1" >&2; echo "  사용: Scripts/check-public.sh [--extra <글자>]..." >&2; exit 64 ;;
  esac
done

export CHECK_EXTRA
CHECK_EXTRA=$(printf '%s\n' ${EXTRA[@]+"${EXTRA[@]}"})

python3 - <<'PY'
import glob, os, plistlib, re, subprocess, sys, json, getpass

def run(*a, text=True):
    return subprocess.run(a, capture_output=True, text=text, check=False).stdout

findings = []   # (분류, 위치, 찾은 글자)
def hit(cat, where, term):
    findings.append((cat, where, term))

# ── 1. 이 맥에서 찾을 글자 모으기 ─────────────────────────
terms = {}   # 글자 -> 분류
def add(cat, t):
    t = (t or "").strip()
    if len(t) >= 3 and t not in terms:
        terms[t] = cat

labels = set()
for f in glob.glob(os.path.expanduser("~/Library/LaunchAgents/*.plist")):
    try:
        with open(f, "rb") as fh:
            lab = plistlib.load(fh).get("Label")
        if lab: labels.add(lab)
    except Exception:
        pass
    labels.add(os.path.basename(f)[:-6])
jobs_json = os.path.expanduser("~/Library/Application Support/Launchduck/jobs.json")
try:
    labels.update(json.load(open(jobs_json, encoding="utf-8")).get("jobs", {}).keys())
except Exception:
    pass
for lab in labels:
    # 시험용 이름(local.launchduck.test.*)과 예시용 이름(com.example.*), 애플 기본 작업은 공개 문서에 나와도 된다
    if lab.startswith(("local.launchduck.test.", "com.example.", "com.apple.")): continue
    add("작업 이름", lab)

home = os.path.expanduser("~")
user = getpass.getuser()
add("내 컴퓨터 경로", home)
add("내 컴퓨터 경로", "/Users/" + user)
add("계정 이름", user)

# 로컬 패턴 파일(리포 밖). 개인 경로·도구 이름은 여기에서만 읽는다.
local_path_res = []   # 추적되면 안 되는 파일 경로 정규식
local_file = os.environ.get("CHECK_PUBLIC_LOCAL") or os.path.expanduser("~/.config/launchduck/check-public.local")
if os.path.isfile(local_file):
    for raw in open(local_file, encoding="utf-8").read().splitlines():
        line = raw.strip()
        if not line or line.startswith("#"): continue
        kind, _, value = line.partition(":")
        kind, value = kind.strip(), value.strip()
        if kind == "term": add("로컬 패턴", value)
        elif kind == "path":
            try: local_path_res.append(re.compile(value))
            except re.error: print("경고: 로컬 패턴 파일의 path 정규식이 올바르지 않아 건너뜁니다: " + value, file=sys.stderr)
        else:
            print("경고: 로컬 패턴 파일에서 알 수 없는 줄을 건너뜁니다: " + line, file=sys.stderr)
else:
    print("경고: 로컬 패턴 파일이 없어 일반 패턴만 검사합니다 (%s). 개인 경로·도구 이름은 검사하지 않았습니다." % local_file, file=sys.stderr)

full = run("id", "-F").strip()
real = run("dscl", ".", "-read", "/Users/" + user, "RealName").replace("RealName:", "").strip()
for n in {full, real}:
    if n:
        add("실명", n)
        for part in n.split():
            if len(part) >= 4: add("실명", part)
# 개발자 인증서 이름("Developer ID Application: 이름 (팀ID)")에는 인증서 주인의 실명이 들어 있다.
for line in run("security", "find-identity", "-v", "-p", "codesigning").splitlines():
    m = re.search(r'"[^":]+: (.+) \([A-Z0-9]{10}\)"', line)
    if m:
        n = m.group(1).strip()
        add("실명", n)
        for part in n.split():
            if len(part) >= 4: add("실명", part)
for e in os.environ.get("CHECK_EXTRA", "").splitlines():
    add("추가 글자", e)

# 이메일 - 현재 git 설정의 주소는 반드시 찾는다. 이력의 모든 주소는 아래에서 허용 목록 방식으로 따로 본다.
for key in ("user.email",):
    add("이메일", run("git", "config", key))

term_bytes = {t.encode(): (c, t) for t, c in terms.items()}
# 사용자 계정 이름은 단어 경계로만 찾는다(짧은 계정 이름이 다른 단어 안에 들어 있어도 걸리지 않게).
user_re = re.compile(rb"(?<![A-Za-z0-9_])" + re.escape(user.encode()) + rb"(?![A-Za-z0-9_])")
email_re = re.compile(rb"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}")
secret_res = [
    (re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----"), "개인 키 블록"),
    (re.compile(rb"gh[pousr]_[A-Za-z0-9]{30,}"), "GitHub 토큰"),
    (re.compile(rb"xox[abprs]-[A-Za-z0-9-]{10,}"), "Slack 토큰"),
    (re.compile(rb"AKIA[0-9A-Z]{16}"), "AWS 키"),
]
# /Users/<이름> 모양: 계정 이름을 몰라도 홈 경로가 남았는지 잡는다. 예시용 이름은 허용한다.
users_path_re = re.compile(rb"/Users/([A-Za-z0-9._-]+)")
ALLOWED_USERS = {b"example", b"Shared", b"name", b"user", b"username", b"yourname", b"you", b"tester"}
# 제3자 고지 원문에 들어 있는 원작자의 공개 이메일은 그대로 두어야 하므로 이메일 모양 찾기에서 뺀다.
EMAIL_EXEMPT_PATHS = {"THIRD_PARTY_NOTICES.md"}
ALLOWED_EMAIL = re.compile(rb"@users\.noreply\.github\.com$|^git@github\.com$|^noreply@anthropic\.com$|@example\.(com|org)$")

def scan(data, where, check_email=True):
    for tb, (cat, t) in term_bytes.items():
        if tb in data:
            hit(cat, where, t)
    if cat_user := user_re.search(data):
        hit("계정 이름", where, user)
    # 이진 파일(그림 등)은 바이트가 우연히 이메일 모양이 되므로 이메일 모양 찾기에서 뺀다. 글자 찾기는 그대로 한다.
    for m in users_path_re.finditer(data):
        if m.group(1) not in ALLOWED_USERS:
            hit("내 컴퓨터 경로", where, m.group(0).decode(errors="replace"))
    for m in ([] if (b"\0" in data or not check_email) else email_re.finditer(data)):
        addr = m.group(0)
        if not ALLOWED_EMAIL.search(addr):
            hit("이메일", where, addr.decode(errors="replace"))
    for rx, name in secret_res:
        if rx.search(data):
            hit("비밀 값", where, name)

INTERNAL_GENERIC = re.compile(r"^DerivedData/")
class _Internal:
    def match(self, path):
        return INTERNAL_GENERIC.match(path) or any(r.match(path) for r in local_path_res)
INTERNAL = _Internal()
SECRET_FILE = re.compile(r"\.(p12|pfx|pem|key|mobileprovision|cer)$|(^|/)\.env($|\.)")

# ── 2. 작업 폴더(추적 파일 + 아직 커밋 안 한 새 파일) ─────────
files = [f for f in run("git", "ls-files", "-co", "--exclude-standard", "-z").split("\0") if f]
for f in files:
    if INTERNAL.match(f): hit("내부 자료", f, "추적되는 경로")
    if SECRET_FILE.search(f): hit("비밀 값", f, "인증서·키 파일")
    if f == "Scripts/check-public.sh": continue
    try:
        data = open(f, "rb").read()
    except OSError:
        continue
    scan(data, "작업 폴더 " + f, check_email=f not in EMAIL_EXEMPT_PATHS)
    scan(f.encode(), "작업 폴더 파일 이름 " + f)

# ── 3. git 이력 전체 ─────────────────────────────────────
# 모든 브랜치·태그에서 닿는 모든 파일 버전(옛 버전 포함)을 읽는다.
objs = run("git", "rev-list", "--objects", "--all").splitlines()
blobs = {}
for line in objs:
    sha, _, path = line.partition(" ")
    if path: blobs.setdefault(sha, path)
if blobs:
    p = subprocess.run(["git", "cat-file", "--batch-check=%(objectname) %(objecttype)"],
                       input="\n".join(blobs) + "\n", capture_output=True, text=True)
    blob_shas = [l.split()[0] for l in p.stdout.splitlines() if l.endswith(" blob")]
    for sha in blob_shas:
        path = blobs[sha]
        if INTERNAL.match(path): hit("내부 자료", "이력 " + path, "이력에 있는 경로")
        if SECRET_FILE.search(path): hit("비밀 값", "이력 " + path, "인증서·키 파일")
        if path == "Scripts/check-public.sh": continue
        data = subprocess.run(["git", "cat-file", "blob", sha], capture_output=True).stdout
        scan(data, "이력 파일 %s (%s)" % (path, sha[:7]), check_email=path not in EMAIL_EXEMPT_PATHS)
# 커밋 작성자·커미터·메시지
meta = subprocess.run(["git", "log", "--all", "--format=commit %h%n%an <%ae>%n%cn <%ce>%n%B%n----"],
                      capture_output=True).stdout
cur = ""
for chunk in meta.split(b"commit ")[1:]:
    cur = chunk.split(b"\n", 1)[0].decode()
    scan(chunk, "이력 커밋 " + cur)
# 브랜치·태그 이름
refs = run("git", "for-each-ref", "--format=%(refname)").encode()
scan(refs, "브랜치·태그 이름")

# ── 4. 필수 파일 ─────────────────────────────────────────
for need in ("README.md", "LICENSE"):
    if not os.path.isfile(need): hit("필수 파일", need, "없음")

# ── 5. 결과 ──────────────────────────────────────────────
uniq = sorted(set(findings))
print("공개 전 점검 - 검사한 파일 %d개, 이력 파일 버전 %d개, 찾은 글자 종류 %d개" % (len(files), len(blobs), len(terms)))
cats = {}
for c, w, t in uniq: cats.setdefault(c, []).append((w, t))
for c in ["작업 이름", "내 컴퓨터 경로", "계정 이름", "이메일", "실명", "추가 글자", "로컬 패턴", "비밀 값", "내부 자료", "필수 파일"]:
    items = cats.get(c, [])
    mark = "✗" if items else "✓"
    print("  %s %s: %d건" % (mark, c, len(items)))
    for w, t in items[:15]:
        print("      - %s  [%s]" % (w, t))
    if len(items) > 15: print("      ... 외 %d건" % (len(items) - 15))
if uniq:
    print("✗ 공개 전 점검 실패 - %d건" % len(uniq), file=sys.stderr)
    sys.exit(1)
print("✓ 공개 전 점검 통과 - 0건")
PY
