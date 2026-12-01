#!/usr/bin/env bash
# Harness PMO の precheck。未着手の指摘（status=open）か、効果確認の時期（merged= は main の squash コミット。マージ後 24〜26 時間・7 日以降）の行があれば exit 0
f="$HOME/Workspace/stamp-cruise-loop/state/harness-findings.md"
git -C "$HOME/Workspace/stamp-cruise-loop" pull -q --rebase origin loop 2>/dev/null
[ -f "$f" ] || exit 1
grep -qE '\| status=open \|' "$f" && exit 0
exec python3 - "$f" <<'PY'
import datetime as dt, re, subprocess, sys
for l in open(sys.argv[1]):
    m = re.search(r"\| status=done \|.*merged=([0-9a-f]{7,40})", l)
    if not m or "effect=" in l or "source=pmo" in l: continue
    main = sys.argv[1].rsplit("/state/", 1)[0].replace("-loop", "")
    subprocess.run(["git", "-C", main, "fetch", "-q", "origin"], capture_output=True)
    r = subprocess.run(["git", "-C", main, "show", "-s", "--format=%cI", m.group(1)], capture_output=True, text=True)
    if r.returncode != 0 or not r.stdout.strip(): sys.exit(0)   # 判定できない行は Harness PMO に見せる（effect=unmeasurable を書かせる）
    age = dt.datetime.now(dt.timezone.utc) - dt.datetime.fromisoformat(r.stdout.strip())
    # 起動するのは 2 回だけ: マージ後 24〜26 時間（最初の判定）と 7 日以降（判定できなければ unmeasurable で閉じる）
    if dt.timedelta(hours=24) <= age < dt.timedelta(hours=26) or age >= dt.timedelta(days=7): sys.exit(0)
sys.exit(1)
PY
