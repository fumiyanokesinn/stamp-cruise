#!/usr/bin/env python3
"""loop/features.json の改変検査。base（既定 origin/main）と比べ、既存項目は passes/evidence 以外を変えていないこと、
項目を消していないこと、passes=true には evidence があること。"""
import json, subprocess, sys, pathlib
root = pathlib.Path(__file__).resolve().parents[2]
base = sys.argv[1] if len(sys.argv) > 1 else "origin/main"
cur = {f["id"]: f for f in json.loads((root / "loop/features.json").read_text())["features"]}
try:
    old_txt = subprocess.run(["git", "-C", str(root), "show", f"{base}:loop/features.json"], capture_output=True, text=True, check=True).stdout
    old = {f["id"]: f for f in json.loads(old_txt)["features"]}
except Exception:
    old = {}
bad = []
for i, f in old.items():
    if i not in cur: bad.append(f"{i}: 削除された"); continue
    for k in ("epic", "description", "steps", "verify"):
        if f.get(k) != cur[i].get(k): bad.append(f"{i}: {k} が変更された")
for i, f in cur.items():
    if f.get("passes") and not f.get("evidence"): bad.append(f"{i}: passes=true なのに evidence が無い")
if bad:
    print("features-guard: FAIL"); [print("  " + b) for b in bad]; sys.exit(1)
print("features-guard: ok")
