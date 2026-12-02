# E-061-ios はじめる・登録（iPhone の土台）

Role: メンバー（PMO 直属。D-433）
目的: setup.md 16 章の C1 と C2 と C3。6.1 の JSON の形で作る。S1 を待たない。C4（画面）はこのあと別の担当が作るので触らない。voyage・explore の部分は、common.md と各設計書の形で差し込める口だけにする。
共通: 読むのは /Users/user/orca/workspaces/stamp-cruise/design-setup/docs/design/setup.md（正本）、/private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/design/common.md、AGENTS.md、docs/architecture.md、~/Workspace/stamp-cruise-loop/state/decisions.md の D-538・D-539・D-433。D-539 は設計書より優先。
Constraints: テストを書かない・回さない（D-433）。PdM・QA・レビューは起動しない。1 人で最後まで作る。実機・本番に触れない。秘密情報を書かない。合図・音・他の機能は作らない（担当外のもの）。ガードに止められたら別の方法を試さず ask。決まっていない振る舞いも ask。
完了: 今のブランチにコミットし（本文に Epic ID、末尾に Co-Authored-By: 実際に書いたモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/<Epic ID>`（force なし、PR なし）。worker_done に SHA、`make check` の末尾、確かめた操作、未確認の点。
Ownership: ios/Packages/StampCore/Sources/StampCore/ の新規ファイルと OwnerStore.swift、ios/StampCruise/Backend/ の新規ファイル だけ。
受入条件: `make gen` のあと `make check A="core app"` が PASS。古い型は消さない（既存テストの組み立てを壊さない）。
