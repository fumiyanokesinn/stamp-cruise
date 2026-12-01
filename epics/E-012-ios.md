Role: ios PM
Epic: E-012-ios 押印の演出と取消（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
押印の気持ちよさ（押し込み → 光の波 → 押印、0.4〜0.8 秒、効果音・振動）と取消・全達成の喜び（ゴールドの星）を画面で味わえる

## 範囲
- やること: 押印アニメーション（Liquid Glass ＋ Core Haptics）、取消（長押し → 確認）、全達成の演出、オフライン案内（D-040）、UI テスト＋スクリーンショット
- やらないこと: 効果音の素材そのもの（E-033。仮音で可）

## 受入条件
（PdM が確定する）

## 参照
- design-mood.md の「音と手応え」
- 契約: decisions.md の E-012-be
- 範囲: decisions.md D-066 (user)・D-067 (PMO)。雰囲気: state/design-mood.md と main の docs/slides/
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲。メンバーは D-051 (PMO)）

## 進め方
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く
- ローカル Supabase・シミュレーターは共有（ロックあり）。make verify は background で回す

## ブランチと worktree
- 作業ブランチ: epic/E-012-ios（base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所
