#!/usr/bin/env python3
"""PreToolUse(Bash) ガード。例外を許さないルールだけをここで強制する（docs/org.md）。
最終防衛線は GitHub の main ルールセット（PR 必須・CI と pmo/approval 必須・最新 main 必須）と、
Codex の sandbox（ネットワーク無し）。このガードは Claude の worker が誤って打つのを手前で止める層。
exit 2 + stderr でブロック。stdin は Claude Code の hook JSON、または --cmd "<command>"（self-test 用）。"""
import datetime, json, os, pathlib, re, subprocess, sys

MAIN_CHECKOUT = str(pathlib.Path.home() / "Workspace/stamp-cruise")
LOG = pathlib.Path.home() / ".local/state/stamp-cruise/guard.log"
CMD = ""

def deny(msg):
    try:
        LOG.parent.mkdir(parents=True, exist_ok=True)
        with LOG.open("a") as f:  # 監査役が読む（コマンドは先頭 200 文字）
            f.write(json.dumps({"at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
                                "cwd": os.getcwd(), "reason": msg, "command": CMD[:200]}, ensure_ascii=False) + "\n")
    except Exception:
        pass
    print(f"[bash-guard] BLOCKED: {msg}", file=sys.stderr)
    sys.exit(2)

def in_pmo_checkout(cwd):
    try:
        top = subprocess.run(["git", "-C", cwd, "rev-parse", "--show-toplevel"], capture_output=True, text=True, timeout=10).stdout.strip()
        br = subprocess.run(["git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True, timeout=10).stdout.strip()
        return top == MAIN_CHECKOUT and br == "main"
    except Exception:
        return False

def main():
    global CMD, LOG
    cwd = os.getcwd()
    if len(sys.argv) > 2 and sys.argv[1] == "--cmd":
        cmd = sys.argv[2]
        LOG = pathlib.Path(os.environ.get("GUARD_LOG", "/dev/null"))
        if len(sys.argv) > 4 and sys.argv[3] == "--cwd": cwd = sys.argv[4]
    else:
        try:
            d = json.load(sys.stdin)
            cmd = d.get("tool_input", {}).get("command", "")
            cwd = d.get("cwd") or cwd
        except Exception:
            sys.exit(0)
    c = " ".join(cmd.split())
    CMD = c

    # 権限つきスクリプト: コマンド全体がその1呼び出しだけ（連結・置換なし）で、PMO の作業場所から
    priv = re.fullmatch(r"(\./)?scripts/(release|pmo)/[a-z-]+\.sh( [\w./:,=@+-]+)*", c)
    if re.search(r"scripts/(release|pmo)/", c):
        if not priv:
            deny("scripts/release・scripts/pmo は単独のコマンドとして実行する（; && | $( ` を付けない）。")
        if not in_pmo_checkout(cwd):
            deny("scripts/release・scripts/pmo は PMO の作業場所（~/Workspace/stamp-cruise, main）からだけ実行できる。")
        sys.exit(0)

    # 1) 履歴破壊・検査の回避
    if re.search(r"\bgit\s+push\b.*(\s--force\b|\s-f\b|\s--force-with-lease\b|\s\+\S+)", c):
        deny("force push は禁止。")
    if re.search(r"\bgit\s+(commit|push)\b.*--no-verify", c):
        deny("--no-verify は禁止（gitleaks を通す）。")
    # 2) main へは push しない（main は PR だけ。ループ状態は loop ブランチ）
    m = re.search(r"\bgit\s+push\b(.*)", c)
    if m and re.search(r"(^|[\s:])(refs/heads/)?main(\s|$)", m.group(1)):
        deny("main へは push しない。PR を作り、PMO の承認後に scripts/release/ship.sh でマージする。")
    if m:
        pos = [t for t in m.group(1).split() if not t.startswith("-")]
        if len(pos) < 2 and subprocess.run(["git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD"],
                                           capture_output=True, text=True).stdout.strip() == "main":
            deny("main ブランチ上で refspec なしの git push は禁止。")
    # 3) 本番・GitHub 設定・マージ・承認に触れる操作は scripts/release・scripts/pmo の中だけ
    forbidden = [
        r"\bsupabase\s+db\s+push\b", r"\bsupabase\s+functions\s+deploy\b", r"\bsupabase\s+secrets\b",
        r"\bsupabase\s+link\b", r"\bsupabase\b.*\s--linked\b", r"\bsupabase\b.*\s--db-url\b", r"\bsupabase\s+projects\b",
        r"\bxcrun\s+altool\b", r"-exportArchive\b", r"\bxcrun\s+notarytool\b",
        r"\bgh\s+pr\s+merge\b", r"\bgh\s+repo\s+(delete|edit|rename|archive)\b", r"\bgh\s+ruleset\b",
        r"\bgh\s+api\b.*(/merges?\b|/statuses/|/rulesets|/protection|/branches/)",
        r"\bgh\s+api\b.*(-X|--method)\s*(DELETE|PUT|PATCH)\b",
        r"\bcurl\b.*api\.github\.com", r"\bcurl\b.*supabase\.(co|com)",
        r"\bget-credentials\b", r"\bsecurity\s+(find|dump|export)", r"\b(psql|pg_dump|pg_restore)\b.*(supabase\.(co|com)|pooler)",
    ]
    for p in forbidden:
        if re.search(p, c):
            deny(f"本番・GitHub 設定・マージ・承認に触れる操作は scripts/release・scripts/pmo 経由だけ（pattern: {p}）。")
    # 4) ガード・権限の外し方
    if re.search(r"\bosascript\b", c) and re.search(r"(System Events|click|keystroke|button)", c, re.I):
        deny("画面の操作（System Events・クリック・キー入力）は禁止。user の確認ダイアログは user が押す。")
    if re.search(r"\bclaude\b.*\s--bare\b", c) or re.search(r"--dangerously-skip-permissions", c):
        deny("hooks・権限を外す起動は禁止。")
    if re.search(r"\.local/state/stamp-cruise/(ai-ledger|spend-approvals)", c) and re.search(r"(>|\btee\b|\brm\b|\bsed\s+-i|\btruncate\b)", c):
        deny("予算台帳・spend 承認はシェルから書き換えない（scripts/ai/run・scripts/pmo だけが書く）。")
    sys.exit(0)

main()
