Role: ios PM
Epic: E-011-ios ルーティン編集（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
ルーティンの追加・編集・複製・並び替え・アーカイブを画面で行える

## 範囲
- やること: ルーティン一覧と編集画面（頻度・曜日・日付・担当者複数・アイコン）、UI テスト＋スクリーンショット
- やらないこと: 押印、通知、所要時間・メモ

## 受入条件
（PdM が確定する）

## 参照
- docs/spec.md 01 ルーティン編集
- 契約: decisions.md の E-011-be（by: backend PM）
- 範囲: decisions.md D-066 (user)・D-067 (PMO)。雰囲気: state/design-mood.md と main の docs/slides/
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲。メンバーは D-051 (PMO)）

## 進め方
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く
- ローカル Supabase・シミュレーターは共有（ロックあり）。make verify は background で回す

## ブランチと worktree
- 作業ブランチ: epic/E-011-ios（base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所
