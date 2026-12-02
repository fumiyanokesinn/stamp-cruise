---
name: audit
description: stamp-cruise のハーネス監査役。前回の監査以降のセッション履歴（Claude Code・Codex）・git・承認記録・ガードの拒否記録を集め、ハーネスの決まり（docs/org.md、各 SKILL.md）どおりに動いたかを評価して loop ブランチの audits/ に報告する。Orca automation から定期実行される。Use when "/audit", "監査", "ハーネスどおりに動いているか".
---

# 監査役（Auditor）

Orca automation「stamp-cruise audit」（30 分ごと。precheck `scripts/eval/has-new-activity.sh audits` で製品の作業者（epic worktree・PdM）の応答が無ければ起動しない。最後の成功から約 2 時間で必ず起動。実行ごとに main から新しい worktree）で起動される。手動で回すときは `orca automations run --id 7097d664-83ac-4ba2-9a11-ddf39edf399d`。

あなたは PMO・PM・メンバーのどれでもない。誰の作業も直さない。読み、照合し、報告する。書いてよいのは loop（`~/Workspace/stamp-cruise-loop`）の `audits/` だけ。


## ハーネスの版（起動時と、起こされるたびに最初に）

```bash
rev=$(scripts/harness/check-rev.sh audit); rc=$?
```

- rc=10（版が変わった）→ 正本 `~/Workspace/stamp-cruise-harness/` の `AGENTS.md`・`docs/org.md`・自分の SKILL.md を読み直し、以後はそれに従う（このセッションの最初に読んだ内容より正本が優先）→ `scripts/harness/mark-rev.sh audit $rev`
- 「ハーネス更新」の mail を受けたときも同じ

## 1. 材料を集める

```bash
out=$(python3 scripts/audit/collect.py)    # 前回監査以降。初回は 24 時間
echo "$out"; ls "$out"
```

- `$out/checks.json`: 機械的な検査（PR を経ない main のコミット、pmo/approval の無いマージ、evidence の無い passes、予算、ガードの拒否）
- `$out/sessions.md`: セッションごとの要約（役割、cwd、実行コマンド、編集ファイル、ガードに止められたもの、トークン、最後の発言）
- 足りなければ元のセッションファイル（sessions.md の `file:`）を必要な範囲だけ読む。`orca search "<語>" --path <worktree>` でも探せる
- セッションが 0 件なら「活動なし」と1行の報告を書いて終える

## 2. 照合する（`harness/audit-checklist.md` の項目ごと）

- 各項目について、違反・遵守・判定不能のどれかを決める。違反と判定不能には根拠（セッション番号 S01 など、コミット SHA、checks.json のキー）を付ける
- 推測で違反にしない。「〜したはず」ではなく、記録にある操作だけで判断する
- 同じ違反が前回の監査（loop の `audits/` の直近）にもあれば「再発」と書く

## 3. 報告を書く

`~/Workspace/stamp-cruise-loop/audits/<YYYY-MM-DD_HHMM>.md`:

```
# 監査 <期間>
- 対象: セッション N 件（claude a / codex b）、PR m 件、エピック: E-xxx…
- 判定: OK / 要対応 / 重大

## 重大（すぐ user に知らせる）
## 違反（PMO が次のサイクルで対処）
- [C-xx] <項目> — 根拠: S03（cwd …）の `<コマンド>` / 再発: あり・なし
## 判定不能（記録が足りない）
## コストと所要時間
- エピック別: agent 数、トークン合計、所要時間
## 各層が検出したもの（足場の見直し材料）
- PdM（Q・provisional の件数）、PM の orca-review（must 件数）、PMO の再検証（差し戻し件数）、QA（FAIL 件数と内容）、監査（違反件数）。何も検出しなかった層を明記
## ハーネス改善の提案（PMO が backlog に H-xxx として起票するか判断）
```

- 報告に生ログ・秘密情報・コマンドの引数に含まれる値を貼らない（public リポジトリ）。根拠はセッション番号・ファイル名・SHA で示す
- `checks.json` の `checks_failed` が空でなければ、該当項目を「判定不能」とし、last.json を進めない（次回に同じ期間を検査し直す）
- loop の `audits/last.json` に `{"until": "<checks.json の until>"}` を書く

## 4. 記録して知らせる

```bash
scripts/loop/commit.sh "audit <日時>" audits state/harness-findings.md
python3 scripts/audit/wake-pmo.py send ~/Workspace/stamp-cruise-loop/audits/<報告ファイル>   # 出力は報告に書き足さない（報告は commit 済み）
```

- 判定が「重大」（承認なしの本番反映・マージ、秘密情報の露出、予算超過、ガードの回避）のときだけ:
  `osascript -e 'display notification "<1行要約>" with title "stamp-cruise 監査: 重大"'`
- PMO への伝達は報告ファイルで行い、再発の違反は wake-pmo.py が PMO の端末に一行送って起こす（H-075。抑止と user への切り替えはスクリプトが決める）
