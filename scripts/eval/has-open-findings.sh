#!/usr/bin/env bash
# Harness PMO の precheck。未着手の指摘（status=open）か、効果確認待ち（status=done で effect= が無く、マージから 24 時間以上）があれば exit 0
f="$HOME/Workspace/stamp-cruise-loop/state/harness-findings.md"
git -C "$HOME/Workspace/stamp-cruise-loop" pull -q --rebase origin loop 2>/dev/null
[ -f "$f" ] || exit 1
grep -qE '\| status=open \|' "$f" && exit 0
exec python3 - "$f" <<'PY'
import datetime as dt, re, subprocess, sys
for l in open(sys.argv[1]):
    m = re.search(r"\| status=done \|.*merged=([0-9a-f]{7,40})", l)
    if not m or "effect=" in l: continue
    t = subprocess.run(["git", "-C", sys.argv[1].rsplit("/state/", 1)[0].replace("-loop", ""), "show", "-s", "--format=%cI", m.group(1)], capture_output=True, text=True).stdout.strip()
    if t and dt.datetime.now(dt.timezone.utc) - dt.datetime.fromisoformat(t) > dt.timedelta(hours=24): sys.exit(0)
sys.exit(1)
PY
