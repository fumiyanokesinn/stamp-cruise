#!/usr/bin/env python3
"""ハーネス評価用の指標を計算する（読み取り専用）。評価役（/harness-eval）が使う。
method 2: message.id で重複除去、文脈は iterations の message ごとの最大、advisor は別枠。
tokens.total は本体の in+out のみ（advisor を含まない）。
軸: context（文脈量）/ tokens（使用量）/ speed（作業量に対する速度）/ parallelism（並列化）/ quality（品質）
出力: artifacts/eval/<日付>/metrics.json と、loop の state/harness-metrics.jsonl への1行追記（傾向の比較用）
usage: scripts/eval/metrics.py [--days 7]
"""
import argparse, datetime as dt, importlib.util, json, pathlib, re, subprocess, statistics

ROOT = pathlib.Path(__file__).resolve().parents[2]
HOME = pathlib.Path.home()
LOOP = HOME / "Workspace/stamp-cruise-loop"
spec = importlib.util.spec_from_file_location("collect", ROOT / "scripts/audit/collect.py")
collect = importlib.util.module_from_spec(spec); spec.loader.exec_module(collect)

def sh(*cmd, cwd=ROOT):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True).stdout

def pct(xs, q):
    xs = sorted(xs); return xs[min(len(xs) - 1, int(len(xs) * q))] if xs else 0

def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--days", type=int, default=7)
    a = ap.parse_args()
    now = dt.datetime.now(dt.timezone.utc); since = now - dt.timedelta(days=a.days)
    th = json.loads((ROOT / "harness/eval-thresholds.json").read_text())
    sess = collect.claude_sessions(since) + collect.codex_sessions(since)
    for s in sess: s["role"] = collect.role_of(s["first_user"], s["agent"])
    m = {"window_days": a.days, "since": since.isoformat(), "until": now.isoformat(), "sessions": len(sess)}

    # context: 文脈の最大量と窓に対する比率、圧縮回数
    win = th["context_window_tokens"]
    peaks = [s["ctx_peak"] for s in sess if s["ctx_peak"]]
    m["context"] = {
        "peak_p50": pct(peaks, .5), "peak_p95": pct(peaks, .95), "peak_max": max(peaks, default=0),
        "sessions_over_warn_ratio": sum(1 for p in peaks if p > win * th["context_warn_ratio"]),
        "compactions_total": sum(s["compactions"] for s in sess),
        "by_role_peak_max": {r: max([s["ctx_peak"] for s in sess if s["role"] == r], default=0) for r in {s["role"] for s in sess}},
    }
    # tokens: 役割別・合計・セッションあたり
    by_role, by_iter = {}, {}
    breakdown = dict.fromkeys(("input", "cache_read", "cache_creation", "output"), 0)
    for s in sess:
        d = by_role.setdefault(s["role"], {"sessions": 0, "in": 0, "out": 0})
        d["sessions"] += 1; d["in"] += s["tokens_in"]; d["out"] += s["tokens_out"]
        breakdown["input"] += s["tokens_in"] if s["agent"] == "codex" else s["tokens_input_uncached"]
        breakdown["cache_read"] += s["tokens_cache_read"]
        breakdown["cache_creation"] += s["tokens_cache_creation"]
        breakdown["output"] += s["tokens_out"]
        for key, counts in s["tokens_by_iter"].items():
            d = by_iter.setdefault(key, {"in": 0, "out": 0})
            d["in"] += counts["in"] + counts["cache_read"] + counts["cache_creation"]
            d["out"] += counts["out"]
    total = sum(s["tokens_in"] + s["tokens_out"] for s in sess)
    m["tokens"] = {"total": total, "by_role": by_role, "breakdown": breakdown, "by_iter_type": by_iter,
                   "per_session_p50": pct([s["tokens_in"] + s["tokens_out"] for s in sess], .5)}

    # speed / 作業量: マージ済み PR、変更行数、エピックのリードタイム（loop の brief 作成 → done）
    prs = json.loads(sh("gh", "pr", "list", "--state", "merged", "--limit", "100", "--json",
                        "number,mergedAt,createdAt,additions,deletions,title") or "[]")
    prs = [p for p in prs if collect.parse_ts(p["mergedAt"]) and collect.parse_ts(p["mergedAt"]) >= since]
    lead = [(collect.parse_ts(p["mergedAt"]) - collect.parse_ts(p["createdAt"])).total_seconds() / 3600 for p in prs]
    lines = sum(p["additions"] + p["deletions"] for p in prs)
    epic_lead = []
    for f in (LOOP / "epics").glob("E-*.md"):
        if ".progress" in f.name or ".qa" in f.name: continue
        ts = sh("git", "log", "--format=%cI", "--", f"epics/{f.name}", cwd=LOOP).split()
        if len(ts) >= 2 and "done" in sh("git", "show", "HEAD:state/backlog.md", cwd=LOOP).split(f.stem)[1][:80]:
            epic_lead.append((collect.parse_ts(ts[0]) - collect.parse_ts(ts[-1])).total_seconds() / 3600)
    agent_hours = sum(((s["end"] - s["start"]).total_seconds() / 3600) for s in sess if s["start"] and s["end"])
    m["speed"] = {"merged_prs": len(prs), "changed_lines": lines, "pr_open_to_merge_h_p50": pct(lead, .5),
                  "epic_lead_time_h": epic_lead, "agent_hours": round(agent_hours, 1),
                  "tokens_per_merged_pr": round(total / len(prs)) if prs else None,
                  "tokens_per_changed_line": round(total / lines) if lines else None}

    # quality: QA の FAIL、差し戻し、CI 失敗、review の must、マージ後の修正、ガード拒否
    epics_txt = "\n".join(f.read_text() for f in (LOOP / "epics").glob("E-*.md")) if (LOOP / "epics").exists() else ""
    runs = json.loads(sh("gh", "run", "list", "--limit", "100", "--json", "conclusion,createdAt,event") or "[]")
    runs = [r for r in runs if collect.parse_ts(r["createdAt"]) and collect.parse_ts(r["createdAt"]) >= since and r["event"] == "pull_request"]
    rv = HOME / ".claude/orca-review/runs"; musts = 0
    for f in rv.glob("*/r1-*.json") if rv.exists() else []:
        try:
            if dt.datetime.fromtimestamp(f.stat().st_mtime, dt.timezone.utc) < since: continue
            musts += sum(1 for x in json.loads(f.read_text()).get("findings", []) if x.get("severity") == "must")
        except Exception: pass
    fixes = [l for l in sh("git", "log", "origin/main", f"--since={since.isoformat()}", "--format=%s").splitlines() if l.startswith("fix")]
    feats = json.loads((LOOP / "state/features.json").read_text())["features"]
    gl = HOME / ".local/state/stamp-cruise/guard.log"
    m["quality"] = {
        "qa_fail_count": len(re.findall(r"QA FAIL|判定: FAIL", epics_txt)),
        "rework_count": len(re.findall(r"差し戻し", epics_txt)),
        "ci_runs": len(runs), "ci_fail_rate": round(sum(1 for r in runs if r["conclusion"] == "failure") / len(runs), 2) if runs else None,
        "review_must_count": musts, "post_merge_fix_commits": len(fixes),
        "features_passing": f'{sum(1 for f in feats if f.get("passes"))}/{len(feats)}',
        "guard_blocks": sum(1 for l in gl.read_text().splitlines() if l.strip() and collect.parse_ts(json.loads(l)["at"]) >= since) if gl.exists() else 0,
    }
    # parallelism: 作業者（PMO・監査・評価以外）のセッションが同時に何本動いていたか。直列になっている時間の割合と、
    # 着手できるのに着手していないエピック（ready なのに todo のまま）を数える
    coord = {"PMO", "auditor", "harness-eval", "harness-pmo", "unknown"}   # 作業者だけを数える
    # 稼働区間: assistant の発言・ツール呼び出しの時刻を、間隔 2 分以内なら同じ区間としてつなぐ（ターンを終えて待っている PM は数えない）。
    # 評価期間 [since, now] で切る
    GAP = dt.timedelta(minutes=2)
    spans = []
    for s in sess:
        if s["role"] in coord: continue
        acts = sorted(a for a in s.get("acts", []) if since <= a <= now)
        if not acts: continue
        a0 = prev = acts[0]
        for a in acts[1:]:
            if a - prev > GAP:
                spans.append((a0, min(prev + dt.timedelta(seconds=30), now), s["role"])); a0 = a
            prev = a
        spans.append((a0, min(prev + dt.timedelta(seconds=30), now), s["role"]))   # 評価期間の終わりで切る
    spans.sort()
    ev = sorted([(a, 1) for a, b, _ in spans] + [(b, -1) for a, b, _ in spans])
    cur = 0; last = None; busy = {}  # busy[n] = 同時に n 本動いていた秒数
    for t, d in ev:
        if last is not None and cur > 0: busy[cur] = busy.get(cur, 0) + (t - last).total_seconds()
        cur += d; last = t
    tot = sum(busy.values()) or 0
    serial = busy.get(1, 0)
    bl = (LOOP / "state/backlog.md").read_text() if (LOOP / "state/backlog.md").exists() else ""
    done = set(re.findall(r"^- (E-[\w-]+) \|.*status: done", bl, re.M))
    ready_idle = []
    for mm in re.finditer(r"^- (E-[\w-]+) \| owner: ([^|]+)\| status: todo \| deps: ([^|]+)\| needs: ([^|]+)\|", bl, re.M):
        if "harness" in mm.group(2): continue
        deps = [x.strip() for x in mm.group(3).split(",") if x.strip() not in ("-", "")]
        openq = set(re.findall(r"^- (Q-\d+)", (LOOP / "state/open-questions.md").read_text(), re.M)) if (LOOP / "state/open-questions.md").exists() else set()
        needs_open = [q for q in re.findall(r"Q-\d+", mm.group(4)) if q in openq] if not mm.group(4).strip().startswith("-") else []
        if all(x in done for x in deps) and not needs_open: ready_idle.append(mm.group(1))
    m["parallelism"] = {
        "worker_sessions": len({id(s) for s in sess if s["role"] not in coord and s.get("acts")}),
        "active_spans": len(spans),
        "worker_busy_hours": round(tot / 3600, 2),
        "avg_concurrency": round(sum(n * sec for n, sec in busy.items()) / tot, 2) if tot else None,
        "max_concurrency": max(busy) if busy else 0,
        "serial_ratio": round(serial / tot, 2) if tot else None,   # 作業者が 1 本だけ動いていた時間の割合
        "ready_but_not_started": ready_idle,                        # 着手できるのに todo のままのエピック
        "in_progress": re.findall(r"^- (E-[\w-]+) \|.*status: (?:in_progress|review)", bl, re.M),
    }
    out = ROOT / "artifacts/eval" / now.astimezone().strftime("%Y-%m-%d_%H%M"); out.mkdir(parents=True, exist_ok=True)
    (out / "metrics.json").write_text(json.dumps(m, ensure_ascii=False, indent=1, default=str))
    with (LOOP / "state/harness-metrics.jsonl").open("a") as f:
        f.write(json.dumps({"at": now.isoformat(), "method": 2, "context": m["context"],
                            "tokens": {k: m["tokens"][k] for k in ("total", "breakdown", "by_iter_type")},
                            "speed": {k: m["speed"][k] for k in ("merged_prs", "changed_lines", "tokens_per_merged_pr")},
                            "parallelism": {k: m["parallelism"][k] for k in ("avg_concurrency", "max_concurrency", "serial_ratio")},
                            "quality": m["quality"]}, ensure_ascii=False, default=str) + "\n")
    print(out)

if __name__ == "__main__":
    main()
