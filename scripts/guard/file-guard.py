#!/usr/bin/env python3
"""PreToolUse(Edit|Write|NotebookEdit) ガード。ハーネスの正本・共通状態・権限設定をエージェントが直接書き換えるのを止める。
ハーネスの変更は harness/H-xxx ブランチで行い、PR と承認を経る（docs/org.md）。"""
import json, os, pathlib, sys
H = pathlib.Path.home()
PROTECTED = [H / "Workspace/stamp-cruise-harness", H / ".local/state/stamp-cruise", H / ".claude/settings.json",
             H / ".claude/settings.local.json", H / ".codex/config.toml"]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
p = d.get("tool_input", {}).get("file_path") or d.get("tool_input", {}).get("notebook_path") or ""
if not p: sys.exit(0)
rp = pathlib.Path(os.path.realpath(os.path.expanduser(p)))
for x in PROTECTED:
    if rp == x or x in rp.parents:
        print(f"[file-guard] BLOCKED: {x} はエージェントが直接書き換えない（ハーネスは PR で変更、状態はスクリプト経由）", file=sys.stderr)
        sys.exit(2)
if rp.name in ("settings.json", "settings.local.json") and rp.parent.name == ".claude":
    print("[file-guard] BLOCKED: .claude/settings*.json は harness/H-xxx の PR でだけ変更する（強制層）", file=sys.stderr)
    sys.exit(2)
sys.exit(0)
