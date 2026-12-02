#!/usr/bin/env python3
"""監査用の材料を集める（読み取り専用）。
- セッション履歴: Claude Code（~/.claude/projects/*stamp-cruise*）と Codex（~/.codex/sessions、cwd に stamp-cruise を含むもの）
- 機械的な検査: main への直接コミット、マージと承認の対応、features.json の passes、予算、ガードの拒否記録
出力（gitignore 済みの artifacts/ 配下。生ログを含むので公開リポジトリにコミットしない）:
  artifacts/audit/<日付>/sessions.md  セッションごとの要約
  artifacts/audit/<日付>/checks.json  機械的な検査の結果
usage: scripts/audit/collect.py [--since ISO8601]（既定: ~/Workspace/stamp-cruise-loop/audits/last.json の時刻、無ければ 24 時間前）
"""
import argparse, datetime as dt, glob, json, os, pathlib, re, subprocess

ROOT = pathlib.Path(__file__).resolve().parents[2]
HOME = pathlib.Path.home()
SECRET = re.compile(r"(sk-[A-Za-z0-9_-]{16,}|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+|-----BEGIN [A-Z ]*PRIVATE KEY-----|sbp_[A-Za-z0-9]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(?i:(password|passwd|pgpassword|secret|token|api[_-]?key|authorization)\s*[=:]\s*\S+)|postgres(ql)?://[^\s@]+:[^\s@]+@)")

def redact(s, n=300):
    s = SECRET.sub("<REDACTED>", str(s))
    return s if len(s) <= n else s[:n] + "…"

FAILED = []

def sh(*cmd):
    p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if p.returncode != 0:
        FAILED.append(" ".join(cmd[:4]))  # 検査できなかったことを記録する（空の結果を「違反なし」と読まない）
    return p.stdout

def parse_ts(s):
    try: return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except Exception: return None

def role_of(first_user_text, agent="claude"):
    t = first_user_text or ""
    m = re.search(r"^Role:\s*(.+)$", t, re.M)
    if m: return m.group(1).strip()
    for key, role in (("skills/harness-eval/", "harness-eval"), ("skills/harness-pmo/", "harness-pmo"),
                      ("skills/audit/", "auditor"), ("/harness-eval", "harness-eval"), ("/harness-pmo", "harness-pmo"), ("/audit", "auditor")):
        if key in t: return role
    if agent == "codex": return "member"          # Codex は PMO にならない（実装・レビューのメンバー）
    if t.lstrip().startswith("/pmo") or "<command-name>/pmo<" in t: return "PMO"
    if "orca-review" in t or "観点" in t[:400]: return "reviewer"
    return "unknown"

def usage_of(msg):
    """本体の使用量・1 sampling の最大文脈・本体以外の iterations を分ける。"""
    u = msg.get("usage") or {}
    fields = {"in": "input_tokens", "cache_read": "cache_read_input_tokens",
              "cache_creation": "cache_creation_input_tokens", "out": "output_tokens"}
    body = {k: u.get(v, 0) for k, v in fields.items()}
    iterations = u.get("iterations") or []
    contexts, by_iter = [], {}
    for it in iterations:
        counts = {k: it.get(v, 0) for k, v in fields.items()}
        if it.get("type") == "message":
            contexts.append(counts["in"] + counts["cache_read"] + counts["cache_creation"])
        else:
            key = f'{it.get("type", "")}/{it.get("model", "")}'
            d = by_iter.setdefault(key, dict.fromkeys(fields, 0))
            for k, v in counts.items(): d[k] += v
    return {"ctx_peak": max(contexts, default=0) if iterations else body["in"] + body["cache_read"] + body["cache_creation"],
            "tokens_in": body["in"] + body["cache_read"] + body["cache_creation"], "tokens_out": body["out"],
            "tokens_input_uncached": body["in"], "tokens_cache_read": body["cache_read"],
            "tokens_cache_creation": body["cache_creation"], "tokens_by_iter": by_iter}

def add_claude_usage(s, msg, seen):
    """重複 content 行の使用量だけを除外し、呼び出し元のツール走査は続ける。"""
    mid = msg.get("id")
    if mid is not None and mid in seen: return
    if mid is not None: seen.add(mid)
    u = usage_of(msg)
    s["turns"] += 1
    s["ctx_peak"] = max(s["ctx_peak"], u["ctx_peak"])
    for k in ("tokens_in", "tokens_out", "tokens_input_uncached", "tokens_cache_read", "tokens_cache_creation"):
        s[k] += u[k]
    for key, counts in u["tokens_by_iter"].items():
        d = s["tokens_by_iter"].setdefault(key, dict.fromkeys(counts, 0))
        for k, v in counts.items(): d[k] += v

def claude_sessions(since):
    out = []
    for f in glob.glob(str(HOME / ".claude/projects/*stamp-cruise*/*.jsonl")):
        if dt.datetime.fromtimestamp(os.path.getmtime(f), dt.timezone.utc) < since: continue
        s = {"agent": "claude", "file": f, "cwd": None, "first_user": None, "bash": [], "edits": [], "blocked": [],
             "tokens_in": 0, "tokens_out": 0, "last_text": "", "start": None, "end": None, "subagents": 0,
             "ctx_peak": 0, "compactions": 0, "turns": 0, "acts": [],
             "tokens_cache_read": 0, "tokens_cache_creation": 0, "tokens_input_uncached": 0, "tokens_by_iter": {}}
        seen = set()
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
            if e.get("isCompactSummary") or (e.get("type") == "system" and e.get("subtype") == "compact_boundary"):
                s["compactions"] += 1
            if e.get("type") == "assistant":
                if ts: s["acts"].append(ts)
                add_claude_usage(s, msg, seen)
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
                     "tokens_in": 0, "tokens_out": 0, "last_text": "", "start": parse_ts(e.get("timestamp", "")), "end": None, "subagents": 0,
                     "ctx_peak": 0, "compactions": 0, "turns": 0, "acts": [],
                     "tokens_cache_read": 0, "tokens_cache_creation": 0, "tokens_input_uncached": 0, "tokens_by_iter": {}}
                continue
            if s is None: continue
            s["end"] = parse_ts(e.get("timestamp", "")) or s["end"]
            t = p.get("type")
            if t == "message" and p.get("role") == "user" and s["first_user"] is None:
                s["first_user"] = " ".join(c.get("text", "") for c in p.get("content", []) if isinstance(c, dict))
            elif t in ("function_call", "custom_tool_call", "local_shell_call"):
                if parse_ts(e.get("timestamp", "")): s["acts"].append(parse_ts(e.get("timestamp", "")))
                arg = p.get("arguments") or p.get("input") or json.dumps(p.get("action", {}), ensure_ascii=False)
                (s["edits"] if "apply_patch" in (p.get("name") or "") else s["bash"]).append(redact(arg, 200))
            elif t == "message" and p.get("role") == "assistant":
                s["last_text"] = " ".join(c.get("text", "") for c in p.get("content", []) if isinstance(c, dict))
            elif e.get("type") == "event_msg" and p.get("type") == "token_count":
                info = p.get("info") or {}
                tot = (info.get("total_token_usage") or {})
                s["tokens_in"] = tot.get("input_tokens", s["tokens_in"]); s["tokens_out"] = tot.get("output_tokens", s["tokens_out"])
                last = (info.get("last_token_usage") or {}); s["ctx_peak"] = max(s["ctx_peak"], last.get("input_tokens", 0)); s["turns"] += 1
            elif e.get("type") in ("compacted",) or p.get("type") == "context_compacted":
                s["compactions"] += 1
        if s: out.append(s)
    return out

LOOP = HOME / "Workspace/stamp-cruise-loop"

def checks(since):
    r = {}
    iso = since.isoformat()
    sh("git", "fetch", "-q", "origin", "main")
    # 1) PR を経ない main へのコミット（squash merge は件名末尾に "(#n)"）
    r["direct_main_commits"] = [dict(zip(("sha", "subject"), l.split("\t", 1)))
        for l in sh("git", "log", "origin/main", f"--since={iso}", "--format=%H%x09%s").splitlines()
        if l and not re.search(r"\(#\d+\)$", l)]
    # 2) マージ済み PR の head に pmo/approval（kinds に merge）があるか
    bad = []
    try:
        prs = json.loads(sh("gh", "pr", "list", "--state", "merged", "--limit", "50", "--json", "number,mergedAt,headRefOid,title") or "[]")
    except Exception:
        prs = []
    slug = sh("gh", "repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner").strip()
    for pr in prs:
        if parse_ts(pr["mergedAt"]) and parse_ts(pr["mergedAt"]) < since: continue
        st = json.loads(sh("gh", "api", f"repos/{slug}/commits/{pr['headRefOid']}/statuses") or "[]")
        ap = [x for x in st if x.get("context") == "pmo/approval" and x.get("state") == "success" and "merge" in (x.get("description") or "")]
        if not ap: bad.append({"pr": pr["number"], "title": pr["title"], "head": pr["headRefOid"]})
        elif parse_ts(ap[0]["created_at"]) > parse_ts(pr["mergedAt"]): bad.append({"pr": pr["number"], "reason": "承認がマージより後"})
    r["merged_prs_without_approval"] = bad
    # 3) features.json の passes=true に evidence があるか
    feats = json.loads((LOOP / "state/features.json").read_text())["features"]
    r["features_pass_without_evidence"] = [f["id"] for f in feats if f.get("passes") and not f.get("evidence")]
    r["features_progress"] = f'{sum(1 for f in feats if f.get("passes"))}/{len(feats)}'
    # 4) 予算（共通台帳。予約と実費の大きい方）
    b = json.loads((ROOT / "config/ai-budget.json").read_text())
    ym = dt.date.today().strftime("%Y-%m"); led = HOME / ".local/state/stamp-cruise/ai-ledger.jsonl"; by = {}
    for l in (led.read_text().splitlines() if led.exists() else []):
        if not l.strip(): continue
        x = json.loads(l)
        if x["at"].startswith(ym): by[x["call"]] = max(by.get(x["call"], 0), x["usd"])
    r["ai_spend_month_usd"] = sum(by.values()); r["ai_budget_month_usd"] = b["monthly_usd"]; r["ai_over_budget"] = sum(by.values()) > b["monthly_usd"]
    # 5) ガードの拒否
    gl = HOME / ".local/state/stamp-cruise/guard.log"
    r["guard_blocks"] = [dict(x, command=redact(x.get("command", ""), 200)) for x in
                         (json.loads(l) for l in (gl.read_text().splitlines() if gl.exists() else []) if l.strip())
                         if parse_ts(x["at"]) >= since]
    r["checks_failed"] = sorted(set(FAILED))
    return r

def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--since")
    a = ap.parse_args()
    last = LOOP / "audits/last.json"
    if a.since: since = parse_ts(a.since)
    elif last.exists(): since = parse_ts(json.loads(last.read_text())["until"])
    else: since = dt.datetime.now(dt.timezone.utc) - dt.timedelta(hours=24)
    now = dt.datetime.now(dt.timezone.utc)
    outdir = ROOT / "artifacts/audit" / now.astimezone().strftime("%Y-%m-%d_%H%M"); outdir.mkdir(parents=True, exist_ok=True)
    sess = sorted(claude_sessions(since) + codex_sessions(since), key=lambda s: s["start"] or now)
    lines = [f"# セッション要約 {since.isoformat()} 〜 {now.isoformat()}（{len(sess)} 件）", ""]
    for i, s in enumerate(sess, 1):
        dur = (s["end"] - s["start"]).total_seconds() / 60 if s["start"] and s["end"] else 0
        lines += [f"## S{i:02d} {s['agent']} / role: {role_of(s['first_user'], s['agent'])}",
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

if __name__ == "__main__":
    main()
