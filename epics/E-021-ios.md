Role: ios PM
Epic: E-021-ios 探索の演出と図鑑（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
着陸 → 光る箇所を 3 つタップ → 発見カード → 帰還の流れで発見を楽しみ、図鑑で集めた生き物を見返せる

## 範囲
- やること: 完成図 10・11・12: 探索の 5 ステップ（STEP 2 からスキップ可、結果は同じ）、発見カード、図鑑（18 種、未発見はシルエットと？？？、発見数）。UI テスト＋スクリーンショット
- やらないこと: 観察水槽（E-022）

## 受入条件
（PdM が確定する）

## 参照
- 目標の見た目: 完成図 https://claude.ai/artifact/8HfeWCfXKDdu8HHxT1L9RJ （D-074 (user)。絵と見本の名前・数字は仮）
- 契約: decisions.md の E-021-be
- 依存: E-032（生物の素材。無ければ仮の線画）
- 範囲: decisions.md D-066 (user)・D-067 (PMO)。雰囲気: state/design-mood.md と main の docs/slides/
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲。メンバーは D-051 (PMO)）

## 進め方
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く
- ローカル Supabase・シミュレーターは共有（ロックあり）。make verify は background で回す

## ブランチと worktree
- 作業ブランチ: epic/E-021-ios（base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所
