# AGENTS.md — stamp-cruise

家族向け習慣化 iOS アプリ「スタンプクルーズ」。Claude Code・Codex 共通のルール。`CLAUDE.md` はこのファイルを読み込むだけ。

## まず読むもの

- 仕様の正本: `docs/spec.md`（スライドは `docs/slides/`）
- 構成と不変条件: `docs/architecture.md`
- 決定済み: `docs/decisions.md` / 未決: `docs/open-questions.md`
- 組織と承認: `docs/org.md`

## 自分の役割を確認する

- Orca の Task spec を受け取った worker は、spec の Role 行に従う（PM なら `/pm <role>` スキル、メンバーなら spec の指示だけを実行）
- Role 行が無い Codex worker はメンバー（実装担当）として、spec の Ownership に書かれたパスだけを編集する

## 守ること（全員）

- 未決事項（`docs/open-questions.md`）に関わる振る舞いを推測で実装しない。`ask` で上位に返す
- `docs/architecture.md` の不変条件を破らない
- 設計原則（罰なし・順位なし・育成義務なし・収集は義務にしない）を破る UI や文言を足さない
- 秘密情報をファイル・ログ・コミットに書かない。このリポジトリは public。認証情報は `eval "$(get-credentials <service>)"` で環境変数に読む（echo しない）
- 本番に触れるコマンド（`supabase db push`、`supabase functions deploy`、TestFlight アップロード、`--linked` 付きの supabase コマンド）を直接打たない。`scripts/release/` 経由だけ（Release PM のみ）
- `main` に直接 push しない。force push しない
- 生成ファイル（`ios/*.xcodeproj`）は編集しない。`ios/project.yml` を直して `make gen` する
- 要求されていない機能・抽象化を足さない。変更は spec の範囲だけ

## コマンド

```bash
make doctor          # 必要ツールの確認
make gen             # XcodeGen で ios/StampCruise.xcodeproj を生成
make db-start        # ローカル Supabase 起動（Docker）
make verify          # 合格判定の唯一の定義（下の全部）
make verify-db       # migrations 適用 + pgTAP（RLS・RPC・冪等・同時実行）
make verify-functions # deno lint/check/test
make verify-core     # swift test（ios/Packages/StampCore）
make verify-app      # xcodebuild build + test（シミュレーター）
make verify-static   # swiftlint + gitleaks
make e2e             # シミュレーターで UI テスト + スクリーンショット（artifacts/screenshots/）
```

- まだ存在しない領域（例: `ios/` 作成前）は SKIP と表示される。SKIP を PASS と報告しない
- テストは変更した領域の `verify-<領域>` で回してよい。PR 前と QA は `make verify` 全体

## 完了の定義（メンバー・PM）

- 受入条件ごとに、それを判別できるテストがある（実装が間違っていたら落ちるテスト）
- 該当する `make verify-<領域>` が通り、出力の末尾を報告に貼る
- RPC を足したら: 冪等（同じ client_id の再送）、他家族からの拒否、同時実行の pgTAP テストを含める
- UI を足したら: `make e2e` のスクリーンショットを撮り、パスを報告する
- 人にしか確認できないもの（`docs/human-gates.md` の種類）は「未確認」と書く。確認済みと書かない

## 規約

- Swift: Swift 6 strict concurrency、SwiftUI、iOS 26 API（Liquid Glass は標準部品優先）。ロジックは StampCore に置き、View は薄く
- SQL: マイグレーションは追記のみ（既存ファイルを書き換えない）。RPC は `security definer` + 先頭で家族チェック + `family_state` FOR UPDATE
- TypeScript: Deno。Edge Functions は外部通信（APNs）と定期処理だけ。ゲームのルールを置かない
- コミット: `feat: / fix: / test: / chore: / docs:`。本文に Epic ID
