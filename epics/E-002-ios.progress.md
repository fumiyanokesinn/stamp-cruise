# E-002-ios progress（ios PM）

- ブランチ: epic/E-002-ios（base origin/main a8cea44。worktree e-002-ios）
- ハーネス版: 76acdae（check-rev rc=10 → 正本と差分なしを確認して mark-rev）
- 着手前 make verify（2026-12-01 23:5x、a8cea44）: static PASS / db PASS / functions SKIP / core PASS / app PASS（3 tests）/ e2e FAIL（1 回目 E001AcceptanceTests.testSampleScreenShowsCoreValueOnScreen「Test crashed with signal kill.」、再実行 1 回も StampCruiseUITests-Runner「Test crashed with signal term before establishing connection.」。同時刻に別 worktree の xcodebuild 2 本が同じシミュレーター 82FA18E0… を使用中＝H-035 の共有競合。記録のみ）/ assets SKIP
- Codex: session usedPercent 100、D-051 (PMO) 未解除 → メンバーは Claude（--agent claude --model claude-sonnet-5-5 --effort medium）
- 前提: E-002-be（seed・RPC）はまだ main に無い（epic/E-002-be 実装中）。e2e の合格確認は E-002-be が main に入ってから取り込んで行う
- gitleaks: ローカル Supabase の固定 publishable key・seed のパスワードの文字列は検出されない（scratch で確認）

## 横断判断
- D-302 (ios PM) を commit（StampCore API・HomeStore の状態遷移・文言・識別子・launch environment・in-memory セッション・Theme・UI テストの繰り返し）

## タスク計画
- wave 1（並列、ファイル重複なし）: E-002-ios-1 StampCore（ios/Packages/StampCore/**）、E-002-ios-2 App の Supabase 接続と DEBUG サインイン（ios/project.yml、ios/StampCruise/Backend/**、ios/StampCruiseTests/**）
- wave 2（wave 1 取り込み後）: E-002-ios-3 gateway adapter・ホームの View・Theme・StampCruiseApp（ios/StampCruise/ の Backend 以外）、E-002-ios-4 UI テスト（ios/StampCruiseUITests/**）
- wave 1 起動（Claude sonnet-5-5 medium、new-child）: E-002-ios-1 StampCore（task_26e80e7b0812 / ctx_4206785acfa1）、E-002-ios-2 App 接続（task_7a141f379bac / ctx_ccc775800b1b）
- E-002-ios-1: worker_done 2b51fe9 → check-ownership ok → merge。PM 実行 make verify-core PASS（XCTest 29 件）。HomeStore を目視（D-302 どおり。保留 client_id は日付が変わっても残る→翌日の再送は SC003 で server 扱い→次の tap で新しい id。許容）
