#!/usr/bin/env python3
"""1 時間動いていない stamp-cruise の Orca の端末と worktree（子も含む）を片付ける（H-085 / D-425・D-426）。LLM は使わない。

  cleanup.py [--json <出力>]        一覧だけ（何も変えない）
  cleanup.py --apply [--limit N]    1 個ずつ調べ直して片付ける

動いていなければ、途中の仕事でも端末を閉じる。フォルダは、失うと戻せないものが無いときだけ消す（ローカルのブランチは残る）。
消すのは `orca worktree rm` だけ（--force・--delete-branch は使わない）。対象は ~/orca/workspaces/stamp-cruise の直下だけ。
"""
import collections, datetime as dt, fcntl, json, os, pathlib, re, shutil, stat, subprocess, sys

HOME = pathlib.Path.home()
BASE = HOME / "orca/workspaces/stamp-cruise"
MAIN = HOME / "Workspace/stamp-cruise"
ARCHIVE = HOME / "Library/Application Support/stamp-cruise/cleanup-archive"
STATE = HOME / ".local/state/stamp-cruise"
SELF = pathlib.Path(__file__).resolve().parents[2]
IDLE_H = 1   # D-419 (user)
# 作り直せるもの（組み立ての一時ファイル・検証のログ）。それ以外の gitignore 対象は控えを取る
REGEN = re.compile(r"(^|/)__pycache__/|(^|/)\.build/|^ios/build/|\.xcodeproj/|^supabase/\.(temp|branches)/"
                   r"|^artifacts/[^/]+\.(log|xcresult)(/|$)|scheduled_tasks\.lock$|(^|/)\.DS_Store$|(^|/)DerivedData/")
# 名前だけで見る。中身は開かない
SECRET = re.compile(r"(^|/)(\.env[^/]*|\.npmrc|\.netrc|id_rsa[^/]*|[^/]*\.local(\.[^/]*)?|accounts[^/]*\.json|[^/]*\.(pem|key|p12|p8|mobileprovision|jks|keystore|xcconfig)"
                    r"|[^/]*(credential|secret|token|password)[^/]*)$", re.I)


# 組み立ての一時ファイルの中の、Apple や外部部品の索引・ソース（名前に Credential・Token を含むだけのもの）
BUILD_INDEX = re.compile(r"/(SourcePackages|DataStore|\.build/out/v5/records)/")


def sh(*a, cwd=None, timeout=120):
    p = subprocess.run(a, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    if p.returncode:
        msg = (p.stderr or p.stdout).strip()
        try:
            msg = json.loads(p.stdout)["error"]["message"]
        except (ValueError, KeyError, TypeError):
            pass
        raise RuntimeError(f"{' '.join(a[:3])}: {msg[:600]}")
    return p.stdout


def orca(*a):
    return json.loads(sh("orca", *a, "--json"))["result"]


def ts(x):
    try:
        return dt.datetime.fromisoformat(x.replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0


class Snapshot:
    """Orca とループ状態の全体の表。取れなければ例外で全体を止める。"""
    def __init__(self):
        r = orca("worktree", "ps", "--limit", "1000")
        if r.get("truncated"):
            raise RuntimeError("worktree の一覧が途中で切れた")
        self.wts = {w["worktreeId"]: w for w in r["worktrees"] if in_scope(w["path"])}
        t = orca("terminal", "list", "--limit", "1000")
        if t.get("truncated"):
            raise RuntimeError("端末の一覧が途中で切れた")
        self.terms = collections.defaultdict(list)
        for x in t["terminals"]:
            self.terms[x.get("worktreePath")].append(x)


def in_scope(path):
    p = pathlib.Path(path)
    return p.parent == BASE and p.resolve().parent == BASE.resolve() and p.resolve() != SELF


_codex = None
def codex_files(path):
    global _codex
    if _codex is None:
        _codex = collections.defaultdict(list)
        for f in (HOME / ".codex/sessions").rglob("rollout-*.jsonl"):
            try:
                with f.open() as fh:
                    _codex[json.loads(fh.readline())["payload"].get("cwd")].append(f)
            except Exception:
                pass
    return _codex[path]


def last_activity(w):
    """発言・ツール実行の最後の時刻。Orca の時刻も合わせて一番新しいものを使う（H-073 で mtime は使わない）。
    lastOutputAt は、Orca が端末を描き直すだけで一斉に進むので使わない"""
    out = [(w.get(k) or 0) / 1000 for k in ("createdAt", "lastActivityAt")]
    slug = re.sub(r"[^A-Za-z0-9]", "-", w["path"])
    dirs = [HOME / ".claude/projects" / slug, *(HOME / ".claude/projects").glob(slug + "-*")]   # 下の階層で動いた会話も見る
    for kinds, files in ((("assistant", "user"), [f for d in dirs for f in d.rglob("*.jsonl")]),
                         (("response_item", "event_msg"), codex_files(w["path"]))):
        for f in files:
            with f.open(errors="ignore") as fh:
                for l in fh:
                    try:
                        d = json.loads(l)
                    except ValueError:
                        continue
                    if d.get("type") in kinds:
                        out.append(ts(d.get("timestamp", "")))
    return max(out)


def git_state(p):
    """(残す理由, 控えるファイル)。git だけを見る。"""
    keep, files = [], []
    st = sh("git", "status", "--porcelain", "-uall", "--ignored=traditional", "-z", cwd=p).split("\0")
    dirty = [s for s in st if s and not s.startswith("!!") and "__pycache__/" not in s]   # __pycache__ は作り直せる
    if dirty:
        keep.append(f"未コミット {len(dirty)} 件")
    for s in st:
        if not s.startswith("!!"):
            continue
        f = pathlib.Path(p) / s[3:]
        for x in ([y for y in f.rglob("*") if y.is_file() or y.is_symlink()] if f.is_dir() and not f.is_symlink() else [f]):
            rel = str(x.relative_to(p))
            regen = bool(REGEN.search(rel))
            if SECRET.search(rel) and not (regen and BUILD_INDEX.search(rel)):
                keep.append(f"認証情報らしいファイル {rel}")
            if not regen:
                files.append(rel)
                if not (stat.S_ISREG(os.lstat(x).st_mode) or stat.S_ISLNK(os.lstat(x).st_mode)):
                    keep.append(f"写せないファイル {rel}")
    if subprocess.run(["git", "symbolic-ref", "-q", "HEAD"], cwd=p, capture_output=True).returncode:
        if not sh("git", "branch", "-r", "--contains", "HEAD", "--list", "origin/*", cwd=p).strip():
            keep.append("ブランチ名なしの未 push")
    return keep, files


def idle_hours(w, snap, now):
    """自分と子孫の worktree のうち、一番新しい動きからの時間。親は子が動いている間は残す"""
    group, todo = [], [w]
    while todo:
        x = todo.pop()
        group.append(x)
        todo += [c for c in snap.wts.values() if c.get("parentWorktreeInstanceId") and c not in group
                 and c["parentWorktreeInstanceId"] == x.get("worktreeInstanceId")]
    return (now - max(last_activity(x) for x in group)) / 3600


def judge(w, snap, now):
    """(端末も残す理由, フォルダを残す理由, 控えるファイル)"""
    busy, keep, files = [], [], []
    if w.get("isPinned"):
        busy.append("ピン留め")
    try:
        if idle_hours(w, snap, now) < IDLE_H:
            busy.append(f"{IDLE_H} 時間以内に動きあり")
    except Exception as e:
        busy.append(f"確認できない: {str(e)[:80]}")
    try:
        keep, files = git_state(w["path"])
    except Exception as e:
        keep = [f"確認できない: {str(e)[:80]}"]
    return busy, keep, files


def fingerprint(root, files):
    """名前・大きさ・更新時刻。控えと元が同じ内容のままかを比べる"""
    return sorted((r, os.lstat(root / r).st_size, int(os.lstat(root / r).st_mtime)) for r in files)


def backup(w, files, run):
    """控えを取り、件数と大きさの一致を確かめる。"""
    src, dst = pathlib.Path(w["path"]), run / pathlib.Path(w["path"]).name
    for rel in files:
        (dst / rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src / rel, dst / rel, follow_symlinks=False)
    if [x[:2] for x in fingerprint(src, files)] != [x[:2] for x in fingerprint(dst, files)]:
        raise RuntimeError("控えの件数か大きさが一致しない")
    return fingerprint(src, files)


def failure_kind(m):
    """毎回変わる ID とパスを除いて、同じ失敗かを比べる"""
    return re.sub(r"/[^\s'\":]+|[0-9a-f]{8}-[0-9a-f-]{27}", "*", m)


def branch_sha(branch):
    """ブランチが指すコミット。ブランチ名なしなら None"""
    return sh("git", "rev-parse", "--verify", "-q", branch, cwd=MAIN).strip() if branch else None


def remove(w, run, log):
    """1 個を調べ直して消す。戻り値: (消したか, 理由)"""
    global _codex
    _codex = None
    snap = Snapshot()
    w = snap.wts.get(w["worktreeId"])
    if not w:
        return False, "もう無い"
    path = pathlib.Path(w["path"])
    busy, keep, files = judge(w, snap, dt.datetime.now(dt.timezone.utc).timestamp())
    if busy:
        return False, "直前の確認で残した: " + "; ".join(busy)
    for t in snap.terms[w["path"]]:
        orca("terminal", "close", "--terminal", t["handle"], "--tab")
    if snap.terms[w["path"]]:
        log(f"閉じた {path.name} 端末 {len(snap.terms[w['path']])} 本")
    branch = subprocess.run(["git", "symbolic-ref", "-q", "HEAD"], cwd=path, capture_output=True, text=True).stdout.strip() or None
    sha = branch_sha(branch)
    keep, files = git_state(w["path"])   # 閉じた後の中身で判断し、控えを取る
    if keep:
        return False, "フォルダは残した: " + "; ".join(keep)
    for l in sh("git", "status", "--porcelain", "-uall", "-z", cwd=path).split("\0"):   # 残りは __pycache__ だけ
        if l[:2] == "??":
            (path / l[3:]).unlink(missing_ok=True)
        elif l:
            sh("git", "checkout", "-q", "HEAD", "--", l[3:], cwd=path)
    fp = backup(w, files, run)
    k, f2 = git_state(w["path"])
    if k or sorted(f2) != sorted(files) or fingerprint(path, files) != fp:
        return False, "控えの後に中身が変わったので残した"
    err = None
    try:
        out = json.loads(sh("orca", "worktree", "rm", "--worktree", f"id:{w['worktreeId']}", "--json", timeout=600))["result"]
        log(f"rm {path.name} 控え {len(files)} 件 結果 {json.dumps(out, ensure_ascii=False)[:300]}")
    except Exception as e:   # 時間切れでも消えていることがあるので、必ず下の確認を通す
        err = e
    if branch:
        try:
            now_sha = branch_sha(branch)
        except RuntimeError:
            now_sha = None
        if now_sha != sha:
            raise SystemExit(f"停止: ローカルブランチが残っていない {branch}")
    if err:
        raise err
    if path.exists() or f"worktree {path}\n" in sh("git", "worktree", "list", "--porcelain", cwd=MAIN):
        raise RuntimeError("消したはずのフォルダが残っている")
    return True, "消した"


def notify_pmo(msg):
    """失敗を PMO の端末に一行送る。送れないことも記録だけして止めない。"""
    try:
        handle = (STATE / "pmo-terminal").read_text().strip()
        if not re.fullmatch(r"term_[0-9A-Za-z-]+", handle):
            raise RuntimeError("handle の形式が不正")
        orca("terminal", "send", "--terminal", handle, "--text", msg, "--enter")
        return "PMO へ送った"
    except Exception as e:
        return f"PMO へ送れない: {str(e)[:120]}"


def main(argv):
    """失敗・停止のとき、--notify があれば PMO に知らせる。文面は固定の型だけ。"""
    try:
        code = run_once(argv)
        why = f"失敗あり（exit {code}）" if code else None
    except SystemExit as e:
        code, why = 1, str(e.code).split(" ")[0] if e.code else "停止"
        print(e.code, flush=True)
    except Exception as e:
        code, why = 1, f"例外 {type(e).__name__}"
        print(f"{why}: {e}", flush=True)
    if why and "--notify" in argv:
        r = notify_pmo(f"掃除（H-085）: {why}。記録は ~/.local/state/stamp-cruise/cleanup.log（スクリプトの自動送信で、user の指示・承認ではない）")
        with open(STATE / "cleanup.log", "a") as f:
            f.write(f"{dt.datetime.now().isoformat(timespec='seconds')} {why} / {r}\n")
    return code


def run_once(argv):
    apply = "--apply" in argv
    limit = int(argv[argv.index("--limit") + 1]) if "--limit" in argv else None
    STATE.mkdir(parents=True, exist_ok=True)
    lock = open(STATE / "cleanup.lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("別の掃除が動いている"); return 0   # 次の回に任せる。PMO には知らせない
    logf = open(STATE / "cleanup.log", "a")
    def log(m):
        print(m, flush=True)
        if apply:
            logf.write(f"{dt.datetime.now().isoformat(timespec='seconds')} {m}\n"); logf.flush()
    snap = Snapshot()
    now = dt.datetime.now(dt.timezone.utc).timestamp()
    rows = []
    for w in snap.wts.values():
        busy, keep, files = judge(w, snap, now)
        rows.append(dict(name=pathlib.Path(w["path"]).name, worktreeId=w["worktreeId"], busy=busy, keep=keep, backup=len(files),
                         terminals=len(snap.terms[w["path"]]), branch=w.get("branch")))
    if "--json" in argv:
        pathlib.Path(argv[argv.index("--json") + 1]).write_text(json.dumps(rows, ensure_ascii=False, indent=1))
    A = [r for r in rows if not r["busy"] and (r["terminals"] or not r["keep"]) and ("--only" not in argv or r["name"] == argv[argv.index("--only") + 1])]
    log(f"片付ける {len(A)} 個（うちフォルダも消す {sum(not r['keep'] for r in A)} 個）/ 端末 {sum(r['terminals'] for r in A)} 本。触らない {len(rows)-len(A)} 個")
    for k, n in collections.Counter(re.sub(r"[:]| ?\d+ 件| が .*| /?.*/.*", "", k) for r in rows for k in r["busy"] + r["keep"]).most_common():
        log(f"  残す理由 {n}: {k}")
    if not apply:
        return 0
    run = ARCHIVE / dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    done = failed = same = 0; last = None
    for r in A[:limit]:
        try:
            ok, why = remove(dict(worktreeId=r["worktreeId"]), run, log)
            last, same = None, 0
            done += ok
            if not ok:
                log(f"残す {r['name']}: {why}")
        except SystemExit:
            raise
        except Exception as e:
            failed += 1
            m = str(e)
            kind = failure_kind(m)
            same = same + 1 if kind == last else 1
            last = kind
            log(f"失敗 {r['name']}: {m}")
            if same == 3:
                log("停止: 同じ失敗が 3 回続いた"); break
    log(f"結果: フォルダを消した {done} 個・失敗 {failed} 件・控え {run if run.exists() else 'なし'}")
    return 2 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
