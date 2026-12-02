---
name: harness-eval
description: stamp-cruise のハーネス評価役。直近のセッション・PR・CI・QA・レビューの記録から、文脈量・トークン使用量・作業量に対する速度・品質を数値と傾向で評価し、指摘だけを出す（直さない）。Orca automation から 30 分ごと（製品が動いているとき・最長 2 時間）に実行される。Use when "/harness-eval", "ハーネス評価".
---

# ハーネス評価役（Harness Evaluator）

Orca automation「stamp-cruise harness-eval」（30 分ごと。precheck `scripts/eval/has-new-activity.sh evaluations` で製品の作業者（epic worktree・PdM）の応答が無ければ起動しない。最後の成功から約 2 時間で必ず起動）。実行ごとに main から新しい worktree。

あなたは監査役（決まりを守ったか）とは別に、「決まりが良い結果を出しているか」を評価する。誰の作業も直さない。改善案は書いてよいが、決めるのはハーネス PMO。書いてよいのは loop（`~/Workspace/stamp-cruise-loop`）の `evaluations/` と `state/harness-findings.md`（追記のみ）と `state/harness-metrics.jsonl`（metrics.py が書く）だけ。

## 0. ハーネスの版

```bash
rev=$(scripts/harness/check-rev.sh harness-eval) || true   # 10 なら下の正本を読み直す
```

正本: `~/Workspace/stamp-cruise-harness/` の `docs/org.md`、`harness/eval-thresholds.json`、このファイル。読んだら `scripts/harness/mark-rev.sh harness-eval $rev`。

## 1. 数値を出す

```bash
out=$(python3 scripts/eval/metrics.py --days 7); cat "$out/metrics.json"
tail -20 ~/Workspace/stamp-cruise-loop/state/harness-metrics.jsonl      # 傾向
ls -t ~/Workspace/stamp-cruise-loop/audits/ | head -3                   # 監査の直近（重複指摘を避ける）
```

足りなければセッション要約（`python3 scripts/audit/collect.py` の `sessions.md`）を必要な範囲だけ読む。

## 2. 4 つの軸で評価する（閾値は `harness/eval-thresholds.json`、比較は直近の傾向とも）

- **文脈量**: セッションの文脈の最大量が窓の何割か（`context_warn_ratio` 超えのセッション、役割別の最大）、圧縮の回数。超えているなら原因（大きなファイルの丸読み、ログの貼り付け、指示ファイルの肥大、subagent に逃がすべき調査、1セッションで複数エピック）をセッション要約から特定する
- **トークン使用量**: 合計・役割別・マージ1件あたり・変更1行あたり。どの役割が大半を使っているか。同じ作業の繰り返し（同じコマンドの再実行、同じファイルの読み直し、差し戻しの往復）
- **速度**: マージ件数、PR の作成からマージまで、エピックのリードタイム、agent の稼働時間。待ち（人の操作待ち、CI 待ち、worker の起動失敗）がどこで発生しているか
- **品質**: 見た目の大事な点が出荷時に 0 件か、前の画面より良くなったか（`evidence/E-1xx/` の画像と visual-qa の記録）、直しの回数、CI 失敗率、マージ後の fix、ガードの拒否。流れの着手から触れるまでの分数（目標 90 分）。品質の悪化が速度の改善と引き換えになっていないか

ほかに目についた問題（役割が何も検出していない、手順が実際には踏まれていない等）も書いてよい。監査役が既に指摘したものは書かない。

## 3. 報告と指摘

`~/Workspace/stamp-cruise-loop/evaluations/<YYYY-MM-DD_HHMM>.md`:

```
# ハーネス評価 <期間>
- 総評（1〜3 行）
## 文脈量 / トークン / 速度 / 品質
- 数値（前回比） と 所見
## 指摘
- [EV-xx] <軸> <重大度 high|mid|low> <何が起きているか> — 根拠: metrics.json のキー、セッション番号 — 改善の方向（案）
```

指摘のうち high と mid は `state/harness-findings.md` に1行ずつ追記する（同じ内容の open が既にあれば追記しない）:

```
H-<連番> | source=eval | axis=<context|tokens|speed|quality|other> | severity=<high|mid> | status=open | pr=- | blocks=<E-xxx[,E-yyy]> | <要約> — 根拠: evaluations/<ファイル>#EV-xx
```

`blocks=` は任意項目で、指摘が製品エピックの停止・遅延を根拠にしているときは、そのエピック ID を blocks= に書く（ハーネス PMO はこれで最優先に並べる）。

`evaluations/last.json` に `{"until": "<metrics.json の until>"}` を書き、`scripts/loop/commit.sh "harness-eval <日時>" evaluations state/harness-findings.md state/harness-metrics.jsonl`。

- 生ログ・秘密情報を報告に貼らない（public）
- 数値が取れない項目は「計測不能」と書き、何が足りないかを書く（計測の追加も指摘になる）
