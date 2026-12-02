#!/usr/bin/env bash
# Orca automation の precheck。製品の作業者（epic worktree・PdM）の応答が前回の until 以降にあれば exit 0（起動する）、無ければ exit 1。
# 数えるもの: Claude の type=assistant 行、Codex の response_item（role が user・developer・system 以外）のうち timestamp が until-5 分より後のもの。
# 数えないもの: PMO・監査・評価・ハーネス PMO のセッション、timestamp の無いメタ行、mtime、git コミット（PMO の journal・H 文書で起動し続けるのを止める）。
# 2 時間以上起動していなければ必ず起動する。連続で飛ばすのは最長 2 時間（判定が壊れた時の heartbeat も兼ねる）。
# last.json が無い・読めない・想定外の例外は exit 0（fail-open。precheck が壊れて監視が黙って止まるのを防ぐ）。
# 現在時刻は HAS_NEW_ACTIVITY_NOW（ISO 8601）で差し替えられる（テスト用）。
# usage: has-new-activity.sh <audits|evaluations>
set -uo pipefail
L="$HOME/Workspace/stamp-cruise-loop"; stamp="$L/$1/last.json"
[ -f "$stamp" ] || exit 0
exec python3 - "$stamp" <<'PY'
import datetime as dt, glob, json, os, pathlib, re, sys

EPIC = re.compile(r"(?i)^e-\d")
PDM = re.compile(r"^Role:\s*pdm", re.M | re.I)

def parse(s):
    d = dt.datetime.fromisoformat(str(s).replace("Z", "+00:00"))
    return d if d.tzinfo else d.replace(tzinfo=dt.timezone.utc)

def lines(f):
    with open(f, errors="ignore") as fh:
        for line in fh:
            try: e = json.loads(line)
            except Exception: continue
            if isinstance(e, dict): yield e

def text_of(c):
    if isinstance(c, str): return c
    if isinstance(c, list):
        return " ".join(x.get("text", "") for x in c if isinstance(x, dict) and isinstance(x.get("text"), str))
    return ""

def after(e, since):
    try: return parse(e["timestamp"]) > since
    except Exception: return False

def claude_active(f, since):
    cwd = first = None; hit = False
    for e in lines(f):
        if cwd is None and isinstance(e.get("cwd"), str): cwd = e["cwd"]
        if first is None and e.get("type") == "user": first = text_of((e.get("message") or {}).get("content"))
        if e.get("type") == "assistant" and after(e, since): hit = True
    if not hit: return False
    if cwd: name = os.path.basename(cwd.rstrip("/"))
    else:
        m = re.search(r"-stamp-cruise-(.+)$", os.path.basename(os.path.dirname(f)))
        name = m.group(1) if m else ""
    return bool(EPIC.match(name)) or bool(PDM.search(first or ""))

def codex_active(f, since):
    cwd = None; hit = False
    for e in lines(f):
        p = e.get("payload") if isinstance(e.get("payload"), dict) else {}
        if e.get("type") == "session_meta" and cwd is None and isinstance(p.get("cwd"), str): cwd = p["cwd"]
        if e.get("type") == "response_item" and p.get("role") not in ("user", "developer", "system") and after(e, since): hit = True
    return hit and bool(cwd) and bool(EPIC.match(os.path.basename(cwd.rstrip("/"))))

try:
    until = parse(json.load(open(sys.argv[1]))["until"])
    now = parse(os.environ["HAS_NEW_ACTIVITY_NOW"]) if os.environ.get("HAS_NEW_ACTIVITY_NOW") else dt.datetime.now(dt.timezone.utc)
    if now - until >= dt.timedelta(hours=2): sys.exit(0)
    since = until - dt.timedelta(minutes=5); t = since.timestamp(); H = pathlib.Path.home()
    for pat, fn in ((".claude/projects/*stamp-cruise*/*.jsonl", claude_active), (".codex/sessions/*/*/*/*.jsonl", codex_active)):
        for f in glob.glob(str(H / pat)):
            try:
                if os.path.getmtime(f) > t and fn(f, since): sys.exit(0)
            except OSError: continue
    sys.exit(1)
except Exception:
    sys.exit(0)
PY
