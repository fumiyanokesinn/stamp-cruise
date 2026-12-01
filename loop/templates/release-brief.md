Role: release PM
Epic: E-xxx <題名>
Skill: /pm release を最初に読み込み、その手順に従う

## 対象
- ブランチ: epic/E-xxx
- SHA: <40桁>（loop/approvals.md の A-xxx と一致）
- 承認: A-xxx (merge) / A-xxx (db-push) / A-xxx (functions) / A-xxx (testflight)

## やること
- [ ] PR 作成（main 向け、本文に Epic ID と QA 結果）
- [ ] CI green を確認
- [ ] squash merge、epic ブランチ削除
- [ ] 本番 DB 反映（承認があれば）
- [ ] Edge Functions デプロイ（承認があれば）
- [ ] TestFlight アップロード（承認があれば）

## 返すもの（worker_done）
- PR URL、merge commit SHA
- 各反映の実行結果の末尾
- 失敗時: どこで止まったか、ロールバックの要否
