Role: ios PM
Epic: E-002-ios 縦切り（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
ホームに今日のタスクが並び、押印ボタンでローカル Supabase の stamp RPC を呼んで押印済みになることを、UI テストとスクリーンショットで示す

## 範囲
- やること: ホーム画面（今日のやること: アイコン・名前・担当者・押印ボタン、頻度は非表示）、Supabase Swift クライアントでローカルに接続、stamp RPC 呼び出し（client_id 付き）、UI テスト＋スクリーンショット。テストユーザーと家族はローカルの seed / テスト用の手順で用意
- やらないこと: ログイン画面・家族作成（E-010）、取消・演出（E-012）、航行表示（E-020）

## 受入条件
（PdM が確定する）

## 参照
- ~/Workspace/stamp-cruise-loop/state/design-mood.md と main の docs/slides/ の画像（ホームの見た目の基準）
- features.json: F-0009
- RPC・テーブルの契約: decisions.md の E-002-be の契約（by: backend PM）
- 依存: epic/E-001、E-002-be
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲を使う）

## 進め方（user 指示 2026-12-01）
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く

## ブランチと worktree
- 作業ブランチ: epic/E-002-ios（この worktree で作成。base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所（回避で押し切らず、そのまま書く）
