#!/usr/bin/env python3
"""PreToolUse(Bash) ガード。例外を許さないルールだけをここで強制する（docs/org.md）。
exit 2 + stderr でブロック。stdin は Claude Code の hook JSON、または --cmd "<command>"（self-test 用）。"""
import datetime, json, os, pathlib, re, subprocess, sys

LOG = pathlib.Path.home() / ".local/state/stamp-cruise/guard.log"
CMD = ""

def deny(msg):
    # 監査役が読む記録（コマンドは先頭 200 文字だけ。秘密を引数に渡さない運用が前提）
    try:
        LOG.parent.mkdir(parents=True, exist_ok=True)
        with LOG.open("a") as f:
            f.write(json.dumps({"at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
                                "cwd": os.getcwd(), "reason": msg, "command": CMD[:200]}, ensure_ascii=False) + "\n")
    except Exception:
        pass
    print(f"[bash-guard] BLOCKED: {msg}", file=sys.stderr)
    sys.exit(2)

def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--cmd":
        cmd = sys.argv[2]
        globals()["LOG"] = pathlib.Path(os.environ.get("GUARD_LOG", "/dev/null"))
    else:
        try:
            cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "")
        except Exception:
            sys.exit(0)
    global CMD
    c = " ".join(cmd.split())
    CMD = c
    via_release = re.search(r"(^|[\s;&|])(\./)?scripts/release/[a-z-]+\.sh\b", c)

    # 1) force push / 履歴破壊
    if re.search(r"\bgit\s+push\b.*(\s--force\b|\s-f\b|\s--force-with-lease\b|\s\+[\w/-]+)", c):
        deny("force push は禁止。")
    if re.search(r"\bgit\s+(commit|push)\b.*--no-verify", c):
        deny("--no-verify は禁止（gitleaks を通す）。")
    # 2) main への直接 push は loop/ と docs/ だけの変更に限る（PMO の承認記録用）
    m = re.search(r"\bgit\s+push\b(.*)", c)
    if m and re.search(r"(\bmain\b|HEAD:main|:refs/heads/main)", m.group(1)):
        try:
            subprocess.run(["git", "fetch", "-q", "origin", "main"], check=False, timeout=30)
            src = "HEAD" if re.search(r"\bHEAD:(refs/heads/)?main\b", m.group(1)) else "main"
            pr = subprocess.run(["git", "diff", "--name-only", f"origin/main...{src}"],
                                capture_output=True, text=True, timeout=30)
            files = pr.stdout.split() if pr.returncode == 0 else ["<git diff 失敗>"]
        except Exception:
            files = ["<unknown>"]
        bad = [f for f in files if not re.match(r"^(loop|docs)/", f)]
        if bad:
            deny(f"main へ直接 push できるのは loop/ docs/ の変更だけ。対象外: {bad[:5]}。PR 経由で。")
    # 3) 本番に触れる操作は scripts/release/ 経由だけ
    prod = [
        r"\bsupabase\s+db\s+push\b", r"\bsupabase\s+functions\s+deploy\b", r"\bsupabase\s+secrets\s+set\b",
        r"\bsupabase\s+link\b", r"\bsupabase\b.*\s--linked\b", r"\bsupabase\b.*\s--db-url\b",
        r"\bsupabase\s+projects\s+delete\b", r"\bxcrun\s+altool\b", r"-exportArchive\b",
        r"\bgh\s+repo\s+(delete|edit)\b", r"\bgh\s+pr\s+merge\b", r"\bgh\s+api\b.*\b(DELETE|--method\s+DELETE)\b",
    ]
    for p in prod:
        if re.search(p, c) and not via_release:
            deny(f"本番・外部設定に触れるコマンドは scripts/release/ 経由だけ（pattern: {p}）。")
    # 4) 承認記録の偽造防止: approvals.md への書き込みはシェルからは禁止（PMO は Edit ツールで追記する）
    if re.search(r"(>|tee\s).*loop/approvals\.md", c) or re.search(r"\bsed\s+-i.*loop/approvals\.md", c):
        deny("loop/approvals.md はシェルから書き換えない。")
    # 5) hooks を読まない起動
    if re.search(r"\bclaude\b.*\s--bare\b", c):
        deny("--bare は hooks を読み込まないので禁止。")
    sys.exit(0)

main()
