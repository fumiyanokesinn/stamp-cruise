#!/usr/bin/env bash
# Orca automation の precheck。前回の until 以降に「監査・評価以外の」動きがあれば exit 0（起動する）、無ければ exit 1。
# 監査役・評価役自身のセッションとコミット（audits/ evaluations/ state/harness-metrics.jsonl state/harness-findings.md）は数えない
# （数えると自分の実行が次の起動条件になり、30 分ごとに必ず起動してしまう）。
# usage: has-new-activity.sh <audits|evaluations>
set -uo pipefail
L="$HOME/Workspace/stamp-cruise-loop"; stamp="$L/$1/last.json"
[ -f "$stamp" ] || exit 0
exec python3 - "$stamp" "$L" <<'PY'
import datetime as dt, glob, json, os, pathlib, subprocess, sys
stamp, L = sys.argv[1], sys.argv[2]
try:
    since = dt.datetime.fromisoformat(json.load(open(stamp))["until"].replace("Z", "+00:00"))
except Exception:
    sys.exit(0)
t = since.timestamp(); H = pathlib.Path.home()
# automation の指示は「/audit …手順は .claude/skills/audit/SKILL.md」の形。slash command がタグ形式で保存されても含まれる語で判定する
SELF = ("skills/audit/SKILL.md", "skills/harness-eval/SKILL.md", "<command-name>/audit<", "<command-name>/harness-eval<", "/audit を実行", "/harness-eval を実行")
def first_user(f):
    for line in open(f, errors="ignore"):
        try: e = json.loads(line)
        except Exception: continue
        if e.get("type") == "user":
            c = (e.get("message") or {}).get("content")
            if isinstance(c, str): return c
            if isinstance(c, list):
                return " ".join(x.get("text", "") for x in c if isinstance(x, dict) and x.get("type") == "text")
        p = e.get("payload") or {}
        if p.get("type") == "message" and p.get("role") == "user":
            return " ".join(x.get("text", "") for x in p.get("content", []) if isinstance(x, dict))
    return ""
for f in glob.glob(str(H / ".claude/projects/*stamp-cruise*/*.jsonl")):
    if os.path.getmtime(f) > t and not any(k in first_user(f) for k in SELF): sys.exit(0)
for f in glob.glob(str(H / ".codex/sessions/*/*/*/*.jsonl")):
    if os.path.getmtime(f) > t and "stamp-cruise" in open(f, errors="ignore").read(4000): sys.exit(0)
subprocess.run(["git", "-C", L, "fetch", "-q", "origin"], capture_output=True)
excl = [":(exclude)audits", ":(exclude)evaluations", ":(exclude)state/harness-metrics.jsonl", ":(exclude)state/harness-findings.md"]
if subprocess.run(["git", "-C", L, "log", "origin/loop", f"--since={since.isoformat()}", "--format=%H", "--", "."] + excl,
                  capture_output=True, text=True).stdout.strip(): sys.exit(0)
if subprocess.run(["git", "-C", L, "log", "origin/main", f"--since={since.isoformat()}", "--format=%H"],
                  capture_output=True, text=True).stdout.strip(): sys.exit(0)
sys.exit(1)
PY
