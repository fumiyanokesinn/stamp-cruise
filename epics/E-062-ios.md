# E-062-ios 報告と航行（iPhone の部品）

Role: メンバー（PMO 直属）
目的: voyage.md の V-C1 と V-C3 の部品。見た目は /private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/ui/page2/ の 06first〜12land に合わせる。動く参考: 同 scratchpad の ui/core/App/App.swift の Sky・Stamp・Arrive。丸を押すと標準メニュー（できた・できなかった・まだ）。HomeScreen・CoreState・CoreGateway は触らず、差し込める部品と型を新規ファイルで作る（組み込みは E-064-ios）。土台の型が要るときは epic/E-061-ios を取り込む。絵の名前は E-060-asset のとおり。絵が無くても落ちない。部品ごとに Preview。
読むもの: /Users/user/orca/workspaces/stamp-cruise/design-voyage/docs/design/voyage.md（正本）、/Users/user/orca/workspaces/stamp-cruise/design-setup/docs/design/setup.md（土台）、/Users/user/orca/workspaces/stamp-cruise/design-explore/docs/design/explore.md（つなぎ目だけ）、AGENTS.md、docs/architecture.md、~/Workspace/stamp-cruise-loop/state/decisions.md の D-433・D-538・D-539・D-541（設計書より優先）。
Constraints: テストを書かない・回さない・直さない。PdM・QA・レビューを起動しない。1 人で作る。実機・本番に触れない。登録・探検・音は作らない。ガードに止められたら別の方法を試さず ask。決まっていない振る舞いも ask。
完了: コミット（本文に Epic ID、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/<Epic ID>`（force なし、PR なし）。worker_done に SHA・make check の末尾・確かめた操作・未確認の点。
Ownership: ios/Packages/StampCore/Sources/StampCore/ の新規 Voyage.swift・ReportSender.swift・ArrivalCue.swift、ios/StampCruise/Voyage/（新規）、ios/StampCruise/Backend/UserDefaultsArrivalMark.swift（新規）だけ。
受入条件: `make gen` のあと `make check A="core app"` が PASS。動きを減らす設定・読み上げ・大きい文字に対応。
