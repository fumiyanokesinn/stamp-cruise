#!/usr/bin/env python3
"""ループ状態の features.json 改変検査。usage: features-guard.py <loop_dir> [base_ref]
base（既定 HEAD = 直前のコミット）と比べ、既存項目の id/epic/description/steps/verify を変えていない・消していないこと、
passes=true には evidence（loop_dir からの相対パスで実在するファイル）があること。base を読めなければ失敗する（初回コミットを除く）。"""
import json, pathlib, subprocess, sys
loop = pathlib.Path(sys.argv[1]); base = sys.argv[2] if len(sys.argv) > 2 else "HEAD"
path = "state/features.json"
cur = {f["id"]: f for f in json.loads((loop / path).read_text())["features"]}
p = subprocess.run(["git", "-C", str(loop), "show", f"{base}:{path}"], capture_output=True, text=True)
has_head = subprocess.run(["git", "-C", str(loop), "rev-parse", "--verify", "-q", base], capture_output=True).returncode == 0
if p.returncode != 0 and has_head:
    print(f"features-guard: FAIL（{base}:{path} を読めない）"); sys.exit(1)
old = {f["id"]: f for f in json.loads(p.stdout)["features"]} if p.returncode == 0 else {}
bad = []
for i, f in old.items():
    if i not in cur: bad.append(f"{i}: 削除された"); continue
    for k in ("epic", "description", "steps", "verify"):
        if f.get(k) != cur[i].get(k): bad.append(f"{i}: {k} が変更された")
for i, f in cur.items():
    sb = f.get("superseded_by")
    if sb and sb not in cur: bad.append(f"{i}: superseded_by の {sb} が無い")
    if f.get("passes"):
        ev = f.get("evidence")
        if not ev: bad.append(f"{i}: passes=true なのに evidence が無い")
        elif not all((loop / e).exists() for e in (ev if isinstance(ev, list) else [ev])): bad.append(f"{i}: evidence のファイルが無い {ev}")
if bad:
    print("features-guard: FAIL"); [print("  " + b) for b in bad]; sys.exit(1)
print("features-guard: ok")
