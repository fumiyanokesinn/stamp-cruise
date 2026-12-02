# E-063-ios 探検・発見・アクアリウム（iPhone の部品）

Role: メンバー（PMO 直属）
目的: explore.md の I1・I3・I4 の部品（タブの枠とホームへの組み込みは除く。E-064-ios が組み込む）。見た目はこの画像に合わせる: /private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/ui/page2/ の 12land〜20info。動く参考: 同 scratchpad の ui/core/App/App.swift の Found と Tank。報告するほど洞くつが近づく、「何かいる…」「のぞいてみる」、発見（ふつう・レア・超レア）、アクアリウム。絵の名前は E-060-asset のとおり（background-explore-path、background-explore-cave、creature-aquaris-*、hammy-*）。絵がまだ無い環境でも落ちない。部品ごとに SwiftUI の Preview を付ける。
読むもの: /Users/user/orca/workspaces/stamp-cruise/design-explore/docs/design/explore.md（正本）、/Users/user/orca/workspaces/stamp-cruise/design-setup/docs/design/setup.md（土台の名前）、AGENTS.md、docs/architecture.md、~/Workspace/stamp-cruise-loop/state/decisions.md の D-433・D-538・D-539（設計書より優先。D-539 の U-3 は「種類ごとに 3 匹まで泳がせ、残りは数」）。
Constraints: テストを書かない・回さない。PdM・QA・レビューを起動しない。1 人で作る。実機・本番に触れない。報告・航行・登録は作らない。ガードに止められたら別の方法を試さず ask。決まっていない振る舞いも ask。
完了: コミット（本文に Epic ID、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/<Epic ID>`（force なし、PR なし）。worker_done に SHA・make check の末尾・確かめた操作・未確認の点。
Ownership: ios/Packages/StampCore/Sources/StampCore/Explore.swift と ExploreStore.swift（新規）、ios/StampCruise/Explore/、ios/StampCruise/Aquarium/ だけ。サーバーへの接続（I2）は書かない。土台の型が要るときは epic/E-061-ios を取り込む。
受入条件: `make gen` のあと `make check A="core app"` が PASS。動きを減らす設定・読み上げ・大きい文字に対応。シミュレーターで部品を見た絵は、組み込みの E-064-ios で撮る（ここでは不要）。
