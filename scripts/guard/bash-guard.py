#!/usr/bin/env python3
"""PreToolUse(Bash) ガード。例外を許さないルールだけをここで強制する（docs/org.md）。
最終防衛線は GitHub の main ルールセット（PR 必須・CI と pmo/approval 必須・最新 main 必須）と、
Codex の sandbox（ネットワーク無し）。このガードは Claude の worker が誤って打つのを手前で止める層。
exit 2 + stderr でブロック。stdin は Claude Code の hook JSON、または --cmd "<command>"（self-test 用）。"""
import datetime, json, os, pathlib, re, shlex, subprocess, sys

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

# release・pmo のパスを含むコマンドのうち、ファイルを扱うだけの単独コマンドの許可リスト（既定は拒否）
SHELL_CHARS = re.compile(r"[;&|<>$`()\\{}*?\[\]~!#]")
CTRL_CHARS = re.compile(r"[\x00-\x08\x0a-\x1f\x7f]")  # 改行・CR・NUL ほか（タブと空白は除く）

def _paths(a):
    return len(a) >= 1 and all(t and not t.startswith("-") for t in a)

def _opts(a, allowed):
    """先頭の -で始まる引数を許可リストと完全一致で検査（各 1 回）。残りを返す。外れたら None。"""
    seen, i = set(), 0
    while i < len(a) and a[i].startswith("-"):
        if a[i] not in allowed or a[i] in seen:
            return None
        seen.add(a[i]); i += 1
    return a[i:]

MSG_CTRL = "scripts/release・scripts/pmo を含むコマンドに、改行・制御文字は使えない。打ち直さず ask する。コミットの文が長ければ -F。"
MSG_CHAIN = "scripts/release・scripts/pmo は単独のコマンドとして実行する（; && | $( ` を付けない）。"
MSG_FORM = ("scripts/release・scripts/pmo を含むコマンドは、許可された形（git add・commit・diff、chmod、cat・ls・wc・head・tail・grep、check-ownership.sh）"
            "だけ通る。読むだけなら Read・Grep を使う前に ask する（D-502）。コミットの文が長ければ -F。")

def file_op_denial(raw):
    """ファイルを扱うだけの単独コマンドなら None、そうでなければ拒否の文。"""
    if SHELL_CHARS.search(raw) or any(w.startswith("=") for w in re.split(r"[ \t]+", raw)):
        return MSG_CHAIN
    try:
        t = shlex.split(raw)
    except ValueError:
        return MSG_CHAIN
    if any(x.startswith("=") for x in t):
        return MSG_CHAIN
    try:
        return None if _safe_file_op(t) else MSG_FORM
    except Exception:  # 想定外の形は拒否（例外で exit 1 にして通さない）
        return MSG_FORM

def _safe_file_op(t):
    if len(t) < 2:
        return False
    head, a = t[0], t[1:]
    if head == "git":
        sub, a = a[0], a[1:]
        if sub == "add":
            return _paths(a[1:] if a[:1] == ["--"] else a)
        if sub == "commit":
            if len(a) < 2 or a[0] not in ("-m", "-F") or not a[1] or a[1].startswith("-"):
                return False
            rest = a[2:]
            return not rest or (rest[0] == "--" and _paths(rest[1:]))
        if sub == "diff":
            i, seen = 0, set()
            while i < len(a) and a[i].startswith("-") and a[i] != "--":
                if a[i] not in ("--no-ext-diff", "--no-textconv", "--cached", "--stat") or a[i] in seen:
                    return False
                seen.add(a[i]); i += 1
            if not {"--no-ext-diff", "--no-textconv"} <= seen:
                return False
            rest = a[i:]
            if "--" in rest:  # commit の後ろに -- とパス。-- は 1 回だけ、前後とも - で始まる引数は拒否
                k = rest.index("--")
                before, after = rest[:k], rest[k + 1:]
                return (not before or _paths(before)) and _paths(after)
            return _paths(rest)
        return False
    if head == "chmod":
        return a[0] in ("+x", "-x", "755", "644", "600") and _paths(a[1:])
    if head == "cat":
        return _paths(a)
    if head in ("ls", "wc"):
        rest = _opts(a, ("-l",))
        return rest is not None and _paths(rest)
    if head in ("head", "tail"):
        if a[:1] == ["-n"]:
            return len(a) > 2 and re.fullmatch(r"[0-9]+", a[1]) is not None and _paths(a[2:])
        return _paths(a)
    if head == "grep":
        rest = _opts(a, ("-n", "-E", "-F", "-c", "-l"))
        return rest is not None and len(rest) >= 2 and _paths(rest)
    if head in ("scripts/harness/check-ownership.sh", "./scripts/harness/check-ownership.sh"):
        rest = a[1:] if a[:1] == ["--harness"] else a
        return len(rest) >= 3 and _paths(rest)
    return False

PUNCT = ";&|()<>`\n"

def commit_n(raw):
    """つないだコマンドのどこかの git commit に短い形の -n（-an・-nm も）があるか。heredoc の手前までを見る。分けられない形は通す。"""
    if "git" not in raw or "commit" not in raw:
        return False
    lx = shlex.shlex(raw, posix=True, punctuation_chars=PUNCT)
    lx.whitespace, lx.commenters = " \t\r", ""
    segs = [[]]
    try:
        for t in lx:
            if t == "<<":
                break
            segs.append([]) if set(t) <= set(PUNCT) else segs[-1].append(t)
    except ValueError:
        return False
    for s in segs:
        g = next((i for i, w in enumerate(s) if w.rsplit("/", 1)[-1] == "git"), None)
        if g is None or s[0] in ("echo", "printf", "grep"):
            continue
        i = g + 1
        while i < len(s) and s[i].startswith("-"):  # git の前置きオプション（-C・-c は値つき）
            i += 2 if s[i] in ("-C", "-c") else 1
        a = iter(s[i + 1:] if s[i:i + 1] == ["commit"] else [])
        for w in a:
            if w == "--":
                break
            if w.startswith("-") and not w.startswith("--"):
                for k, ch in enumerate(w[1:]):
                    if ch == "n":
                        return True
                    if ch in "mFCctuS":  # 値をとる形。残りは値の一部（-m・-F・-C・-c・-t は最後なら次の語が値）
                        if k == len(w) - 2 and ch in "mFCct":
                            next(a, None)
                        break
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
            cmd = d["tool_input"]["command"]
            cwd = d.get("cwd") or cwd
        except Exception:
            cmd = None
        if not isinstance(cmd, str):
            deny("hook の入力が読めない、または command が文字列でないため止めた。打ち直さず ask する。")
    raw = cmd.strip()  # 末尾だけの改行などは落とす。空白をつぶす前の文字列で判定する
    c = " ".join(cmd.split())
    CMD = c

    # 権限つきスクリプト: コマンド全体がその1呼び出しだけ（連結・置換なし）で、PMO の作業場所から
    priv = re.fullmatch(r"(\./)?scripts/(release|pmo)/[a-z-]+\.sh( [\w./:,=@+-]+)*", c)
    if re.search(r"scripts/(release|pmo)/", raw):
        if CTRL_CHARS.search(raw):
            deny(MSG_CTRL)
        if not priv:
            why = file_op_denial(raw)  # ファイルを扱うだけの単独コマンドは先へ進める（以降の 1)〜4) も検査する）
            if why:
                deny(why)
        else:
            if not in_pmo_checkout(cwd):
                deny("scripts/release・scripts/pmo は PMO の作業場所（~/Workspace/stamp-cruise, main）からだけ実行できる。")
            sys.exit(0)

    # 1) 履歴破壊・検査の回避
    if re.search(r"\bgit\s+push\b.*(\s--force\b|\s-f\b|\s--force-with-lease\b|\s\+\S+)", c):
        deny("force push は禁止。")
    if re.search(r"\bgit\s+(commit|push)\b.*--no-verify", c):
        deny("--no-verify は禁止（gitleaks を通す）。")
    if commit_n(raw):
        deny("git commit の -n は禁止（--no-verify と同じ。gitleaks を通す）。打ち直さず ask する。")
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
