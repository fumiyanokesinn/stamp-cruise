# 開発組織（PMO → PM → メンバー）

Orca の入れ子オーケストレーションで動く。上位は下位を worker として起動し、下位は `worker_done` / `ask` で上位に返す。

```
user（仕様・体験・予算・契約・人の確認）
 ├ Auditor  Claude / Orca automation（毎日 23:00 JST・独立）  skill: /audit
 └ PMO  Claude Opus / Orca coordinator（stamp-cruise のメイン worktree）  skill: /pmo
     ├ PdM          Claude / worker（仕様の穴・受入条件）  skill: /pdm
     ├ Backend PM   Claude / worker（epic worktree）  skill: /pm backend
     ├ iOS PM       Claude / worker                    skill: /pm ios
     ├ Asset PM     Claude / worker                    skill: /pm asset
     ├ QA PM        Claude / worker（独立検証）         skill: /pm qa
     └ Release PM   Claude / worker                    skill: /pm release
          └ メンバー
              ├ 実装: Codex worker（Codex 枠切れ時は Claude worker）
              ├ 観点レビュー: orca-review（Codex / Claude worker）
              └ 反証・目視: Claude subagent（skeptic / finding-verifier / visual-qa / rls-attacker）
```

## 役割

- **user**: 仕様・体験・予算の決定、外部サービスの契約、`docs/human-gates.md` の確認。ループからの質問は `docs/open-questions.md` に集約されたものだけに答えればよい
- **PMO**: バックログの優先順位、エピックの切り出しと PM への発注、すべての承認、技術判断の記録（`docs/decisions.md`）、user への報告とエスカレーション。プロダクトのコードは書かない。編集してよいのは `loop/` と `docs/` だけ
- **PdM**: 仕様の穴・矛盾・曖昧さの洗い出し。影響が小さく可逆なものは仮決定（provisional）して記録し、体験・原則・データの不可逆性に関わるものは推奨案つきの質問として user に上げる。エピック着手前に受入条件を判別可能な形に書き、検証方法を付ける（generator と evaluator の事前合意＝sprint contract の役）
- **Auditor（監査役）**: ハーネスどおりに動いたかを、セッション履歴（Claude Code・Codex）・git・承認記録・ガードの拒否記録から定期的に評価する。PMO の指揮下に置かない（PMO 自身も監査対象）。書くのは `loop/audits/` だけ。重大な違反は macOS 通知で user に直接知らせ、それ以外は報告ファイルで PMO に渡す。照合項目は `harness/audit-checklist.md`
- **Backend PM**: `supabase/`（スキーマ・RLS・RPC・Edge Functions・seed・pgTAP テスト）
- **iOS PM**: `ios/`（App・Widget・StampCore・UI テスト・スクリーンショット）
- **Asset PM**: `assets/` と `scripts/ai/`（AI 生成、Blender 後処理、USDZ 書き出し、予算台帳）
- **QA PM**: 実装に関わらない独立検証。`make verify`、シミュレーター E2E、スクリーンショットの目視、セキュリティと否定的観点のレビュー、仕込みバグでの検出力確認。判定（PASS / FAIL）を返すだけで、修正はしない
- **Release PM**: PR 作成、CI 監視、main へのマージ、本番 DB・Edge Functions の反映、TestFlight アップロード。PMO の承認記録が無いと実行できない（`scripts/release/` が検査する）

## 承認権（すべて PMO）

- main へのマージ: QA PM の PASS + CI green → PMO が `loop/approvals.md` に承認を記録 → Release PM が実行
- 本番 DB 反映・Edge Functions デプロイ・TestFlight アップロード: 同上。承認記録のコミット SHA と、反映対象の SHA が一致しないと `scripts/release/` が拒否する
- 有料 AI 呼び出し: 1回の上限内は Asset PM が自動で実行し、台帳に記録する。1回の上限を超えるものは PMO の承認が必要。月の上限を超えるものは user の判断（PMO も承認できない）
- 仕様・体験・予算の変更: user だけ。PMO・PdM は推奨案つきの質問として上げる
- 仕様の小さな穴（表示文言、空状態、並び順、演出秒数の初期値、seed の仮値）: PdM が仮決定し `docs/decisions.md` に provisional で記録。user はいつでも覆せる

## 職務の分離

- 実装した PM は、自分のエピックを PASS にできない。PASS を出せるのは QA PM だけ
- QA PM に渡すのは、エピックの目的・受入条件・差分だけ。実装 PM の報告文や経緯は渡さない
- 反証役（finding-verifier）には、指摘とコードだけを渡す

## 流れ（1エピック）

1. PMO: `loop/backlog.md` から依存が解けた最上位のエピックを選ぶ。未決事項に依存していれば `blocked` にして次へ
2. PMO → PdM: `/pdm epic E-xxx`。受入条件と検証方法を確定し、features.json に項目を足す。user 判断が要る穴が出たら `blocked`
3. PMO → 担当 PM: エピック概要（`loop/templates/epic-brief.md`）を Task にして起動
4. PM: タスクに分解し、メンバーに Task spec（`loop/templates/task-spec.md`）を出す。Codex が実装する
5. PM: メンバーの成果を自分で `make verify-<領域>` で再実行し、orca-review でレビュー。`GATE: OK` まで回す
6. PM → PMO: `worker_done`（ブランチ、SHA、検証結果の末尾、未解決）
7. PMO → QA PM: QA 依頼（`loop/templates/qa-brief.md`）。QA PM は PASS / FAIL を返す。FAIL なら PMO が指摘を担当 PM に差し戻す（同じ PM の端末に follow-up）
8. PMO: PASS なら承認を記録し、Release PM に依頼（`loop/templates/release-brief.md`）
9. Release PM: PR → CI green → squash merge → 必要なら本番反映・TestFlight → `worker_done`
10. PMO: `loop/backlog.md` と `loop/journal.md` を更新し、人の確認が要るものを `docs/human-gates.md` に積んで、次のエピックへ

## 止まる条件（PMO が user に報告して待つ）

- 実行できるエピックが無い（全部 `blocked` か完了）
- 同じエピックの差し戻しが 3 回に達した
- 予算の月上限に達した
- 外部サービスの認証情報が無い・期限切れ（Keychain 登録は user が行う）
- worker が人の操作待ちで止まった（Codex の承認ダイアログなど）

## ブランチ

- `main`: 常にデプロイ可能。直接 push しない
- `epic/E-xxx`: PM の worktree。メンバーの成果はここに集める
- `task/E-xxx-n`: メンバーの worktree（PM の worktree の子）。PM が epic ブランチに取り込む

## 足場の見直し（コストに見合うか）

Anthropic の報告では、マルチエージェントは単一チャットの約15倍のトークンを使い、各部品は「モデル単独ではできないこと」の仮定にすぎない。PMO は `loop/journal.md` にエピックごとの所要時間と起動した agent 数を残し、Phase 0 完了時と以後 5 エピックごとに次を見直す。

- 小さなエピック（1 領域・タスク 1〜2 個）は PM を挟まず、PMO が直接メンバーを起動する「近道」を使ってよい。その場合も QA PM の判定と承認の流れは省かない
- QA PM・PdM が何も検出しない状態が続く観点は、観点ごと外す候補にする
- 並列のメンバーは互いの判断を知らない。横断的な判断（UI の様式、命名、エラー表示）は PM が先に決めて `docs/decisions.md` に書き、全 Task spec で読ませる

参考:
- https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
- https://www.anthropic.com/engineering/harness-design-long-running-apps
- https://www.anthropic.com/engineering/multi-agent-research-system
- https://cognition.com/blog/dont-build-multi-agents
- https://openai.com/index/harness-engineering/
- https://code.claude.com/docs/en/best-practices
