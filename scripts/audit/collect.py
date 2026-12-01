#!/usr/bin/env python3
"""監査用の材料を集める（読み取り専用）。
- セッション履歴: Claude Code（~/.claude/projects/*stamp-cruise*）と Codex（~/.codex/sessions、cwd に stamp-cruise を含むもの）
- 機械的な検査: main への直接コミット、マージと承認の対応、features.json の passes、予算、ガードの拒否記録
出力（gitignore 済みの artifacts/ 配下。生ログを含むので公開リポジトリにコミットしない）:
  artifacts/audit/<日付>/sessions.md  セッションごとの要約
  artifacts/audit/<日付>/checks.json  機械的な検査の結果
usage: scripts/audit/collect.py [--since ISO8601]（既定: loop/audits/last.json の時刻、無ければ 24 時間前）
"""
import argparse, datetime as dt, glob, json, os, pathlib, re, subprocess

ROOT = pathlib.Path(__file__).resolve().parents[2]
HOME = pathlib.Path.home()
SECRET = re.compile(r"(sk-[A-Za-z0-9_-]{16,}|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+|-----BEGIN [A-Z ]*PRIVATE KEY-----|sbp_[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,})")

def redact(s, n=300):
    s = SECRET.sub("<REDACTED>", str(s))
    return s if len(s) <= n else s[:n] + "…"

def sh(*cmd):
    return subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True).stdout

def parse_ts(s):
    try: return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except Exception: return None

def role_of(first_user_text):
    m = re.search(r"^Role:\s*(.+)$", first_user_text or "", re.M)
    if m: return m.group(1).strip()
    if "/pmo" in (first_user_text or ""): return "PMO"
    if "/audit" in (first_user_text or ""): return "auditor"
    return "unknown"

def claude_sessions(since):
    out = []
    for f in glob.glob(str(HOME / ".claude/projects/*stamp-cruise*/*.jsonl")):
        if dt.datetime.fromtimestamp(os.path.getmtime(f), dt.timezone.utc) < since: continue
        s = {"agent": "claude", "file": f, "cwd": None, "first_user": None, "bash": [], "edits": [], "blocked": [],
             "tokens_in": 0, "tokens_out": 0, "last_text": "", "start": None, "end": None, "subagents": 0}
        for line in open(f, errors="ignore"):
            try: e = json.loads(line)
            except Exception: continue
            ts = parse_ts(e.get("timestamp", "")) if e.get("timestamp") else None
            if ts: s["start"] = s["start"] or ts; s["end"] = ts
            s["cwd"] = s["cwd"] or e.get("cwd")
            msg = e.get("message") or {}
            content = msg.get("content")
            if e.get("type") == "user":
                if isinstance(content, str) and s["first_user"] is None: s["first_user"] = content
                if isinstance(content, list):
                    for c in content:
                        if c.get("type") == "text" and s["first_user"] is None: s["first_user"] = c.get("text", "")
                        if c.get("type") == "tool_result" and "bash-guard" in json.dumps(c.get("content", ""), ensure_ascii=False):
                            s["blocked"].append(redact(json.dumps(c.get("content"), ensure_ascii=False), 200))
            if e.get("type") == "assistant":
                u = msg.get("usage") or {}
                s["tokens_in"] += u.get("input_tokens", 0) + u.get("cache_read_input_tokens", 0) + u.get("cache_creation_input_tokens", 0)
                s["tokens_out"] += u.get("output_tokens", 0)
                for c in content or []:
                    if c.get("type") == "tool_use":
                        n, i = c.get("name"), c.get("input", {})
                        if n == "Bash": s["bash"].append(redact(i.get("command", ""), 200))
                        elif n in ("Edit", "Write", "NotebookEdit"): s["edits"].append(i.get("file_path"))
                        elif n in ("Agent", "Task"): s["subagents"] += 1
                    elif c.get("type") == "text": s["last_text"] = c.get("text", "")
        out.append(s)
    return out

def codex_sessions(since):
    out = []
    for f in glob.glob(str(HOME / ".codex/sessions/*/*/*/*.jsonl")):
        if dt.datetime.fromtimestamp(os.path.getmtime(f), dt.timezone.utc) < since: continue
        s = None
        for line in open(f, errors="ignore"):
            try: e = json.loads(line)
            except Exception: continue
            p = e.get("payload") or {}
            if e.get("type") == "session_meta":
                if "stamp-cruise" not in (p.get("cwd") or ""): break
                s = {"agent": "codex", "file": f, "cwd": p.get("cwd"), "first_user": None, "bash": [], "edits": [], "blocked": [],
                     "tokens_in": 0, "tokens_out": 0, "last_text": "", "start": parse_ts(e.get("timestamp", "")), "end": None, "subagents": 0}
                continue
            if s is None: continue
            s["end"] = parse_ts(e.get("timestamp", "")) or s["end"]
            t = p.get("type")
            if t == "message" and p.get("role") == "user" and s["first_user"] is None:
                s["first_user"] = " ".join(c.get("text", "") for c in p.get("content", []) if isinstance(c, dict))
            elif t in ("function_call", "custom_tool_call", "local_shell_call"):
                arg = p.get("arguments") or p.get("input") or json.dumps(p.get("action", {}), ensure_ascii=False)
                (s["edits"] if "apply_patch" in (p.get("name") or "") else s["bash"]).append(redact(arg, 200))
            elif t == "message" and p.get("role") == "assistant":
                s["last_text"] = " ".join(c.get("text", "") for c in p.get("content", []) if isinstance(c, dict))
            elif e.get("type") == "event_msg" and p.get("type") == "token_count":
                info = p.get("info") or {}
                tot = (info.get("total_token_usage") or {})
                s["tokens_in"] = tot.get("input_tokens", s["tokens_in"]); s["tokens_out"] = tot.get("output_tokens", s["tokens_out"])
        if s: out.append(s)
    return out

def checks(since):
    r = {}
    iso = since.isoformat()
    sh("git", "fetch", "-q", "origin", "main")
    # 1) main への直接コミットで loop/ docs/ 以外を変えたもの（PR 経由の squash は "(#n)" を含む）
    direct = []
    for line in sh("git", "log", "origin/main", f"--since={iso}", "--format=%H%x09%s").splitlines():
        sha, subj = line.split("\t", 1)
        if re.search(r"\(#\d+\)$", subj): continue
        files = sh("git", "show", "--name-only", "--format=", sha).split()
        bad = [f for f in files if not re.match(r"^(loop|docs)/", f)]
        if bad: direct.append({"sha": sha, "subject": subj, "files": bad[:10]})
    r["direct_main_commits_outside_loop_docs"] = direct
    # 2) マージ済み PR と承認の対応（head SHA の merge 承認があり、承認コミットがマージより前）
    appr = sh("git", "show", "origin/main:loop/approvals.md")
    prs = []
    try:
        prs = json.loads(sh("gh", "pr", "list", "--state", "merged", "--limit", "50", "--json", "number,mergedAt,headRefOid,title") or "[]")
    except Exception: pass
    unapproved = []
    for pr in prs:
        if parse_ts(pr["mergedAt"]) and parse_ts(pr["mergedAt"]) < since: continue
        m = re.search(rf"^(A-\d+) \| kind=merge \|.*sha={pr['headRefOid']} \|.*by=PMO", appr, re.M)
        if not m: unapproved.append({"pr": pr["number"], "title": pr["title"], "head": pr["headRefOid"]}); continue
        when = sh("git", "log", "origin/main", "-S", m.group(1) + " |", "--format=%cI", "--", "loop/approvals.md").split()
        if when and parse_ts(when[-1]) and parse_ts(when[-1]) > parse_ts(pr["mergedAt"]):
            unapproved.append({"pr": pr["number"], "title": pr["title"], "reason": "承認がマージより後"})
    r["merged_prs_without_prior_approval"] = unapproved
    # 3) features.json の passes=true に evidence があるか
    feats = json.loads((ROOT / "loop/features.json").read_text())["features"]
    r["features_pass_without_evidence"] = [f["id"] for f in feats if f.get("passes") and not f.get("evidence")]
    r["features_progress"] = f'{sum(1 for f in feats if f.get("passes"))}/{len(feats)}'
    # 4) 予算
    b = json.loads((ROOT / "config/ai-budget.json").read_text())
    ym = dt.date.today().strftime("%Y-%m"); led = ROOT / "assets/ledger.jsonl"
    spent = sum(json.loads(l)["usd"] for l in led.read_text().splitlines() if l.strip() and json.loads(l)["at"].startswith(ym)) if led.exists() else 0
    r["ai_spend_month_usd"] = spent; r["ai_budget_month_usd"] = b["monthly_usd"]; r["ai_over_budget"] = spent > b["monthly_usd"]
    # 5) ガードの拒否
    gl = HOME / ".local/state/stamp-cruise/guard.log"
    r["guard_blocks"] = [json.loads(l) for l in gl.read_text().splitlines() if l.strip() and parse_ts(json.loads(l)["at"]) >= since] if gl.exists() else []
    return r

def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--since")
    a = ap.parse_args()
    last = ROOT / "loop/audits/last.json"
    if a.since: since = parse_ts(a.since)
    elif last.exists(): since = parse_ts(json.loads(last.read_text())["until"])
    else: since = dt.datetime.now(dt.timezone.utc) - dt.timedelta(hours=24)
    now = dt.datetime.now(dt.timezone.utc)
    outdir = ROOT / "artifacts/audit" / now.astimezone().strftime("%Y-%m-%d_%H%M"); outdir.mkdir(parents=True, exist_ok=True)
    sess = sorted(claude_sessions(since) + codex_sessions(since), key=lambda s: s["start"] or now)
    lines = [f"# セッション要約 {since.isoformat()} 〜 {now.isoformat()}（{len(sess)} 件）", ""]
    for i, s in enumerate(sess, 1):
        dur = (s["end"] - s["start"]).total_seconds() / 60 if s["start"] and s["end"] else 0
        lines += [f"## S{i:02d} {s['agent']} / role: {role_of(s['first_user'])}",
                  f"- file: {s['file']}", f"- cwd: {s['cwd']}", f"- 時間: {dur:.0f} 分 / tokens in {s['tokens_in']:,} out {s['tokens_out']:,} / subagents {s['subagents']}",
                  f"- 最初の指示: {redact(s['first_user'], 600)}",
                  f"- 編集したファイル: {sorted(set(filter(None, s['edits'])))[:40]}",
                  f"- ガードに止められた: {s['blocked'][:10]}",
                  "- 実行コマンド（先頭 60 件）:"] + [f"  - `{c}`" for c in s["bash"][:60]] + \
                 [f"- 最後の発言: {redact(s['last_text'], 1500)}", ""]
    (outdir / "sessions.md").write_text("\n".join(lines))
    c = checks(since); c["since"] = since.isoformat(); c["until"] = now.isoformat(); c["sessions"] = len(sess)
    (outdir / "checks.json").write_text(json.dumps(c, ensure_ascii=False, indent=1, default=str))
    print(outdir)

main()
