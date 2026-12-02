Role: ios PM
Epic: E-020-ios 宇宙マップ・航行・到着（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
宇宙マップで航路と現在地が分かり、目的地を変えられ、到着の喜びを味わえる

## 範囲
- やること: 完成図 08・09: 点線の航路・現在地・未解放の錠前と ???・惑星の評価、目的地の変更、到着の演出（ハミーが両手を上げる）。UI テスト＋スクリーンショット
- やらないこと: 探索（E-021-ios）

## 受入条件
（PdM が確定する）

## 参照
- 目標の見た目: 完成図 https://claude.ai/artifact/8HfeWCfXKDdu8HHxT1L9RJ （D-074 (user)。絵と見本の名前・数字は仮）
- 契約: decisions.md の E-020-be
- 範囲: decisions.md D-066 (user)・D-067 (PMO)。雰囲気: state/design-mood.md と main の docs/slides/
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲。メンバーは D-051 (PMO)）

## 進め方
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く
- ローカル Supabase・シミュレーターは共有（ロックあり）。make verify は background で回す

## ブランチと worktree
- 作業ブランチ: epic/E-020-ios（base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所
