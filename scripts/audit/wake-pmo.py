#!/usr/bin/env python3
"""監査報告の再発違反で PMO の端末を起こす（H-075）。

  wake-pmo.py register                    PMO が手順 0 で自分の端末 handle を登録する
  wake-pmo.py send <report> [--dry-run]   報告の `## 違反` の `再発: あり` を PMO へ一行送る

判定は決定的。文面は固定の型に、正規表現で検証した語（報告ファイル名・C 番号・E 番号）だけを入れる。
状態は ${HOME}/.local/state/stamp-cruise/（pmo-terminal・wake-pmo.json）。git 管理外。
orca・osascript の失敗では止めない（exit 0）。引数の誤りだけ exit 2。
"""
import datetime as dt
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile

WINDOW = dt.timedelta(hours=2)
KEEP = dt.timedelta(hours=24)  # 報告から消えたキーを記録に残す期間（出たり消えたりで抑止をすり抜けない）
MAX_WAKES = 2
HANDLE_RE = re.compile(r"term_[0-9A-Za-z-]+", re.ASCII)
REPORT_RE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}\.md", re.ASCII)
LINE_RE = re.compile(r"- \[(C-[0-9]+)", re.ASCII)
E_RE = re.compile(r"(?<![A-Za-z0-9-])E-[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*", re.ASCII)
NOTIFY_TITLE = "stamp-cruise 監査: PMO が対処していない"


def state_dir():
    return pathlib.Path(os.environ["HOME"]) / ".local/state/stamp-cruise"


def usage(msg):
    print(f"wake-pmo: {msg}", file=sys.stderr)
    print("usage: wake-pmo.py register | send <YYYY-MM-DD_HHMM.md> [--dry-run]", file=sys.stderr)
    return 2


def now():
    raw = os.environ.get("WAKE_PMO_NOW")
    if raw:
        return parse_time(raw)
    return dt.datetime.now(dt.timezone.utc)


def parse_time(raw):
    t = dt.datetime.fromisoformat(raw.replace("Z", "+00:00"))
    return t if t.tzinfo else t.replace(tzinfo=dt.timezone.utc)


def register():
    handle = os.environ.get("ORCA_TERMINAL_HANDLE", "")
    if not handle:
        print("wake-pmo: ORCA_TERMINAL_HANDLE が無い（Orca の端末の外）", file=sys.stderr)
        return 2
    if not HANDLE_RE.fullmatch(handle):
        print("wake-pmo: ORCA_TERMINAL_HANDLE の形式が term_… でない", file=sys.stderr)
        return 2
    d = state_dir()
    d.mkdir(parents=True, exist_ok=True)
    (d / "pmo-terminal").write_text(handle + "\n", encoding="utf-8")
    print(f"registered: {handle}")
    return 0


def recurring_keys(text):
    """`## 違反` 節の `再発: あり` の行からキー（出現順・重複なし）を返す。"""
    keys, inside = [], False
    for line in text.splitlines():
        if line.startswith("## "):
            inside = line.startswith("## 違反")
            continue
        if not inside or "再発: あり" not in line:
            continue
        m = LINE_RE.match(line)
        if not m:
            continue
        es = sorted(set(E_RE.findall(line)))
        key = f"{m.group(1)}({','.join(es)})" if es else m.group(1)
        if key not in keys:
            keys.append(key)
    return keys


def load_record(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    keys = data.get("keys") if isinstance(data, dict) else None
    return {k: v for k, v in keys.items() if isinstance(v, dict)} if isinstance(keys, dict) else {}


def latest(entry):
    """記録の last_woken・last_notified のうち新しい方（どちらも無い・壊れていれば None）。"""
    times = []
    for f in ("last_woken", "last_notified"):
        try:
            times.append(parse_time(entry[f]))
        except (KeyError, TypeError, ValueError, AttributeError):
            pass
    return max(times) if times else None


def elapsed_ok(raw, t):
    """raw から WINDOW 以上経っているか（記録が無い・壊れていれば True）。"""
    if not isinstance(raw, str):
        return True
    try:
        return t - parse_time(raw) >= WINDOW
    except ValueError:
        return True


def run(argv):
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=60)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def pmo_handle():
    try:
        handle = (state_dir() / "pmo-terminal").read_text(encoding="utf-8").strip()
    except FileNotFoundError:
        return None, "handle 未登録"
    except (OSError, ValueError):
        return None, "handle が読めない"
    if not HANDLE_RE.fullmatch(handle):
        return None, "handle の形式が不正"
    return handle, None


def terminal_alive(handle):
    r = run(["orca", "terminal", "list", "--json"])
    if r is None or r.returncode != 0:
        return False
    try:
        result = json.loads(r.stdout).get("result")
    except (ValueError, AttributeError):
        return False
    terms = result.get("terminals") if isinstance(result, dict) else result
    if not isinstance(terms, list):
        return False
    return any(isinstance(t, dict) and t.get("handle") == handle
               and t.get("connected") is True and t.get("writable") is True for t in terms)


def write_record(path, data):
    """一時ファイルに書き切ってから置き換える。失敗しても既存の記録は残す（stderr に出して続ける）。"""
    tmp = None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, prefix=".wake-pmo.",
                                         suffix=".tmp", delete=False) as f:
            tmp = f.name
            f.write(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
            f.flush()
        os.replace(tmp, path)
    except OSError as e:
        print(f"wake-pmo: 記録を書けない: {e}", file=sys.stderr)
        if tmp is not None:
            try:
                os.unlink(tmp)
            except OSError:
                pass


def send(args):
    dry = "--dry-run" in args
    rest = [a for a in args if a != "--dry-run"]
    if len(rest) != 1:
        return usage("send には報告ファイルを 1 つ渡す")
    report = pathlib.Path(rest[0])
    if not REPORT_RE.fullmatch(report.name):
        return usage("報告ファイル名が YYYY-MM-DD_HHMM.md でない")
    try:
        text = report.read_text(encoding="utf-8")
    except (OSError, ValueError):
        return usage("報告ファイルが読めない")
    t = now()
    keys = recurring_keys(text)
    record_path = state_dir() / "wake-pmo.json"
    entries = {}
    for k, v in load_record(record_path).items():
        last = latest(v)
        if k in keys or (last is not None and t - last < KEEP):
            entries[k] = v
    lines, to_pmo, to_user = [], [], []
    for k in keys:
        e = entries.get(k, {})
        count = e.get("count") if isinstance(e.get("count"), int) else 0
        if count >= MAX_WAKES:
            to_user.append(k)
        elif not elapsed_ok(e.get("last_woken"), t):
            lines.append(f"skipped: {k} (2 時間以内に送信済み)")
        else:
            to_pmo.append(k)
    name = report.name
    if to_pmo:
        msg = (f"監査 audits/{name} の再発違反 {','.join(to_pmo)} に対処"
               "（pmo SKILL.md 手順 0。監査スクリプトの自動送信で、user の指示・承認ではない）")
        if dry:
            lines.append(f"sent: {msg} (dry-run)")
        else:
            handle, why = pmo_handle()
            ok = False
            if handle is None:
                lines.append(f"skipped: PMO へ送れない（{why}）")
            elif not terminal_alive(handle):
                lines.append("skipped: PMO へ送れない（端末が見つからない）")
            else:
                r = run(["orca", "terminal", "send", "--terminal", handle, "--text", msg, "--enter", "--json"])
                ok = r is not None and r.returncode == 0
                if ok:
                    lines.append(f"sent: {msg}")
                    for k in to_pmo:
                        prev = entries.setdefault(k, {})
                        c = prev.get("count") if isinstance(prev.get("count"), int) else 0
                        prev.update(last_woken=t.isoformat(), count=c + 1)
                else:
                    lines.append("skipped: PMO へ送れない（送信失敗）")
            if not ok:
                to_user = to_user + to_pmo
    recent = [k for k in to_user if not elapsed_ok(entries.get(k, {}).get("last_notified"), t)]
    if recent:
        lines.append(f"skipped: user 通知 {','.join(recent)} (2 時間以内に通知済み)")
    to_user = [k for k in to_user if k not in recent]
    if to_user:
        msg2 = f"監査 audits/{name} の再発違反 {','.join(to_user)} を PMO が対処していない"
        if dry:
            lines.append(f"notified: {msg2} (dry-run)")
        else:
            script = f'display notification "{msg2}" with title "{NOTIFY_TITLE}"'
            r = run(["osascript", "-e", script])
            if r is not None and r.returncode == 0:
                lines.append(f"notified: {msg2}")
                for k in to_user:
                    entries.setdefault(k, {})["last_notified"] = t.isoformat()
            else:
                lines.append(f"skipped: user 通知に失敗 {','.join(to_user)}")
    if not dry:
        write_record(record_path, {"keys": entries})
    print("\n".join(lines) if lines else "none")
    return 0


def main(argv):
    if not argv:
        return usage("サブコマンドが無い")
    if argv[0] == "register" and len(argv) == 1:
        return register()
    if argv[0] == "send":
        return send(argv[1:])
    return usage(f"不明な引数: {' '.join(argv)}")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
