# Read ツールで読んだ台帳 49〜142 行（cwd が e-032-asset の 47 回）の書き写し。列: 予約の時刻 確定の時刻 call 予約usd 確定usd
RAW = """
13:46:23 13:46:52 14fd4d4a33f9 0.3 0.054185
13:47:43 13:48:38 1ce6a6e9d95b 0.3 0.05432
13:48:39 13:49:12 88a6825372ef 0.3 0.054305
13:49:13 13:49:59 2741c3f88204 0.3 0.05433
13:49:59 13:50:56 f0fa3c8cc5c0 0.3 0.054265
13:52:39 13:53:10 39d2eb522be5 0.3 0.063107
13:54:06 13:54:39 5a19bdb83ca2 0.3 0.062922
13:54:39 13:55:40 63e389ceb6df 0.3 0.062937
13:55:41 13:56:40 012b4ca9be6e 0.3 0.062982
13:56:40 13:57:16 cd8c522106bc 0.3 0.062887
13:57:16 13:58:11 19d09026d478 0.3 0.062887
13:58:11 13:58:48 a073e3cc1ec6 0.3 0.062912
13:59:12 13:59:39 922c28e164a8 0.6 0.041965
13:59:39 14:00:09 f4c83ef3559a 0.3 0.053955
14:00:42 14:01:17 49ae26063a86 0.3 0.062927
14:01:17 14:02:13 99044ac7d0e1 0.3 0.062917
14:02:13 14:02:48 890bbad97129 0.3 0.063002
14:02:48 14:03:44 c577cee848be 0.3 0.062982
14:03:45 14:04:38 4847afcfcb40 0.3 0.062907
14:04:38 14:05:37 731ea0826372 0.3 0.062987
14:05:37 14:06:09 7251735035b2 0.3 0.062997
14:06:53 14:07:51 376819e5fd58 0.3 0.063052
14:07:51 14:08:16 f8dd872c416b 0.6 0.04229
14:08:22 14:08:55 e403ab00f475 0.3 0.054335
14:09:07 14:09:53 20ac2c13eda2 0.6 0.042395
14:09:53 14:10:52 26eb0a94cda0 0.3 0.062667
14:11:11 14:12:00 24ef86698969 0.6 0.042285
14:12:01 14:12:56 b24115968336 0.3 0.062577
14:12:59 14:13:41 d1af4916e663 0.6 0.042355
14:13:41 14:14:10 26cf1e9830c6 0.6 0.04205
14:16:33 14:17:33 0f01911253c1 0.3 0.063092
14:17:33 14:18:05 ee80736e7403 0.3 0.063072
14:18:06 14:18:47 76e1832a9e32 0.6 0.04261
14:18:52 14:19:45 570e04a7634b 0.3 0.062672
14:19:48 14:20:34 225b6708f9b6 0.6 0.04247
14:26:14 14:26:53 f332445a7335 0.3 0.062867
14:26:53 14:27:35 c59dc1de5cf5 0.6 0.04278
15:32:29 15:33:38 441a0a1b7ddd 0.3 0.063172
15:33:39 15:34:41 2b2b933010c8 0.3 0.063132
15:34:41 15:35:42 2f09031a272c 0.3 0.062962
15:35:43 15:36:20 40c48f3c0265 0.3 0.063112
15:37:47 15:38:29 40b052fe8b37 0.3 0.063572
15:39:07 15:40:16 5e41f2d24f9a 0.3 0.063717
15:40:32 15:41:38 94539f04f7a0 0.3 0.063747
16:45:01 16:45:40 212172175390 0.3 0.063262
16:45:40 16:46:47 19809d089dfb 0.3 0.063157
16:46:47 16:47:53 b93b3da1eb5f 0.3 0.063197
"""
import json, os, re, sys
ledger = [l.split() for l in RAW.strip().splitlines()]
by = {l[2]: l for l in ledger}
assert len(by) == len(ledger) == 47
prog = sys.argv[1]; src = sys.argv[2]
rows = []
sec = open(prog, encoding="utf-8").read().split("## 生成の記録", 1)[1].split("\n## ", 1)[0]
for m in re.finditer(r"^\| (\d+) \| (\w{12}) \| (\S+) \| (\S+) \| (\S+) \| (\S+) \| (\S+) \|$", sec, re.M):
    rows.append(m.groups())
err = []
if not (0 < len(rows) <= 100): err.append(f"行数 {len(rows)}")
if [int(r[0]) for r in rows] != list(range(1, len(rows) + 1)): err.append("番号が連番でない")
calls = [r[1] for r in rows]
if len(set(calls)) != len(calls): err.append("call が重複")
if set(calls) != set(by): err.append(f"表と台帳の call が一致しない: {set(calls) ^ set(by)}")
adopted = {}
for n, call, at, target, use, res, setl in rows:
    l = by.get(call)
    if not l: continue
    if at != f"2026-12-02T{l[0]}+09:00": err.append(f"{call} 時刻 {at} {l[0]}")
    if float(res) != float(l[3]) or float(setl) != float(l[4]): err.append(f"{call} 金額")
    if use not in ("採用", "不採用"): err.append(f"{call} 採否 {use}")
    if use == "採用": adopted.setdefault(target, []).append((call, float(setl), l))
names = [f"{k}/{f[:-5]}" for k in ("creature", "background", "planet") for f in sorted(os.listdir(f"{src}/{k}")) if f.endswith(".json") and not f.startswith("trial-")]
if sorted(adopted) != sorted(names): err.append(f"採用の対象が sidecar と違う: {set(adopted) ^ set(names)}")
for t in names:
    if len(adopted.get(t, [])) != 1: err.append(f"{t}: 採用が {len(adopted.get(t, []))} 行"); continue
    s = json.load(open(f"{src}/{t}.json", encoding="utf-8"))
    call, usd, l = adopted[t][0]
    if s["cost_usd"] != usd: err.append(f"{t}: sidecar {s['cost_usd']} 表 {usd}")
    # sidecar の created_at（UTC）が確定の時刻と 3 秒以内
    h, m, sec_ = (int(x) for x in l[1].split(":"))
    c = re.match(r"2026-12-02T(\d\d):(\d\d):(\d\d)", s["created_at"])
    d = (int(c[1]) + 9) * 3600 + int(c[2]) * 60 + int(c[3]) - (h * 3600 + m * 60 + sec_)
    if abs(d) > 3: err.append(f"{t}: created_at と確定の差 {d} 秒")
print(f"表 {len(rows)} 行 / 台帳 {len(ledger)} 回 / 採用 {sum(map(len, adopted.values()))} 件 / sidecar {len(names)} 件 / 確定の合計 {sum(float(l[4]) for l in ledger):.6f} USD")
print("PASS" if not err else "NG\n" + "\n".join(err)); sys.exit(bool(err))
