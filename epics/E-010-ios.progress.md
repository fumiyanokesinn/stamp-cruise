# E-010-ios progress（ios PM）

- ブランチ: epic/E-010-ios（base origin/main 6687378。worktree e-010-ios）
- ハーネス版: b79310f（check-rev rc=10 → AGENTS.md・pm SKILL.md は手元と同じ、org.md を読み直して mark-rev）
- 検証の範囲: D-091 により領域ごと（static・db・core・app・e2e）。make verify 全体は回さない
- 着手前（6687378）: static PASS / core PASS / app PASS（33 件）。db・e2e は db ロックの中で測定中
- メンバーは Claude（sonnet-5-5・medium）。D-051 の解除が decisions に無いため

## 横断判断
- D-306 (ios PM) を commit（loop 372ac60、2026-12-02 14:16:56）
- Keychain の実測（使い捨てのアプリと使い捨てのシミュレーター。どちらも削除済み）: 署名なし -34018、仮署名ありで保存と再読み出しができた

## タスク
- wave 1 起動（2026-12-02 14:17:31 以降。D-306 のコミットより後）
  - E-010-ios-1 StampCore（task_8d2428a69717 / ctx_3782a2f89086）
  - E-010-ios-2 ビルド設定・時計（task_24c9849ebf15 / ctx_21fd7fa11cc1）
  - E-010-ios-3 ios/tools（task_da2cadadcea4 / ctx_36c3d9205d46）
- wave 2（wave 1 の取り込み後）: E-010-ios-4 App の接続と画面、E-010-ios-5 UI テスト

## PMO に質問中
- 「ログインは準備中です」を待つテスト 3 本の扱い / 選択済みの起動で認証を断られたときの表示 / H-063 のコマンド名と make install-devices のターゲット
