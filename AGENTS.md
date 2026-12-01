# AGENTS.md — stamp-cruise

家族向け習慣化 iOS アプリ「スタンプクルーズ」。Claude Code・Codex 共通。`CLAUDE.md` はこのファイルを読み込むだけ。ここは目次と、コードから分からない決まりだけを書く。

## 読むもの

- 仕様: `docs/spec.md`（スライド `docs/slides/`）/ 構成と不変条件: `docs/architecture.md` / 組織・承認・ループ: `docs/org.md`
- ループの状態（別ブランチ `loop` の worktree）: `~/Workspace/stamp-cruise-loop/`
  - `state/decisions.md`（決定済み。横断的な判断はここに従う）、`state/open-questions.md`（未決）、`state/human-gates.md`（人の確認待ち）
  - `epics/E-xxx.md`（エピックの brief と受入条件）

## 役割

- Orca の Task spec を受け取った worker は、spec の Role 行に従う（PM・PdM・QA は該当スキル、メンバーは spec の指示だけ）
- Role 行が無い Codex worker はメンバー（実装担当）。spec の Ownership に書かれたパスだけを編集する

## 決まり（全員）

- 未決事項に関わる振る舞いを推測で実装しない。`ask` で上位に返す
- `docs/architecture.md` の不変条件と、仕様の設計原則（罰なし・順位なし・育成義務なし・収集を義務にしない）を破らない
- 秘密情報をファイル・ログ・コミット・コマンド引数に書かない（public リポジトリ）。本番・外部サービスの認証情報を読むのは `scripts/release/`・`scripts/pmo/`・`scripts/ai/` の中だけ（ガードが `get-credentials` の直接実行を止める）
- main に push しない（main は PR だけ。マージは PMO の `scripts/release/ship.sh`）。force push しない。本番・GitHub 設定に触れる操作は `scripts/release/`・`scripts/pmo/` 経由だけ（PMO のみ）。Claude はガード（hook）が止める。Codex は sandbox でネットワークが無い
- 生成物（`ios/*.xcodeproj`）は編集しない。`ios/project.yml` を直して `make gen`
- 要求されていない機能・抽象化を足さない。変更は spec の範囲だけ

## コマンド

```bash
make doctor   # 必要ツール
make gen      # XcodeGen
make db-start # ローカル Supabase（Docker）
make verify   # 合格判定の唯一の定義: static db functions core app e2e assets（未作成の領域は SKIP と表示。SKIP を PASS と報告しない）
make verify-<static|db|functions|core|app|assets> / make e2e   # 領域ごと
```

## 完了の定義

- 受入条件ごとに、実装が間違っていたら落ちるテストがある
- 報告に、実行したコマンドと出力の末尾（`artifacts/verify.log`）、UI ならスクリーンショットのパスを貼る。「通った」だけの報告はしない
- RPC を足したら: 冪等（同じ client_id の再送）・他家族からの拒否・同時実行の pgTAP テスト
- 人にしか確認できないもの（手応え・発熱・見た目の好み・実ログイン・実通知・TestFlight）は「未確認」と書く

## 規約

- Swift 6 strict concurrency、SwiftUI、iOS 26（Liquid Glass は標準部品優先）。ロジックは StampCore、View は薄く
- SQL: マイグレーションは追記のみ。RPC は `security definer` + `set search_path` + 先頭で家族チェック + `family_state` FOR UPDATE
- TypeScript（Deno）: Edge Functions は外部通信と定期処理だけ。ゲームのルールを置かない
- コミット: `feat: / fix: / test: / chore: / docs:`、本文に Epic ID。末尾に `Co-Authored-By` 行は付けてよい
