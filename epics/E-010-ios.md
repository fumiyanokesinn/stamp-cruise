Role: ios PM
Epic: E-010-ios 認証と家族（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
アプリを入れた夫婦が、サインアップ／ログイン → 家族を作る or 招待コードで参加 → 子どもメンバーを足す、までを画面で行えるようにする

## 範囲
- やること: サインアップ・ログイン画面（メール＋パスワード、確認メールなし）、家族作成・招待コードの表示と入力、子どもメンバーの追加、ログイン状態の保持、UI テスト＋スクリーンショット
- やらないこと: パスワード再設定（D-032 (PdM provisional)）、退出・解散、初回起動のハミー紹介（D-046 (PMO)）

## 受入条件
（PdM が確定する）

## 参照
- ~/Workspace/stamp-cruise-loop/state/design-mood.md と main の docs/slides/ の画像
- RPC・テーブルの契約: decisions.md の E-010-be の契約（by: backend PM）
- 依存: E-002-ios、E-010-be の契約
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲。メンバーは D-051 (PMO) に従う）

## 進め方（user 指示 2026-12-01）
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く

## ブランチと worktree
- 作業ブランチ: epic/E-010-ios（base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所（回避で押し切らず、そのまま書く）
