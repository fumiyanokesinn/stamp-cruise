Role: asset PM
Epic: E-030-trial お試し生成（E-030 受入条件 12・13）
Skill: /pm asset を最初に読み込み、その手順に従う

## 目的
E-030 のパイプラインと H-016 の scripts/ai/image-openai（main c60262e で入った）を実 API でつなぎ、2 枚以内のお試し生成で、生成 → 採用 → 書き出し → 検査 が通り、台帳と sidecar の金額が一致することを確かめる。

## 範囲
- やること: epics/E-030.md の受入条件 12（D-102 (PdM provisional) E-030 の 2 枚: creature 透過 generations 1 枚、background を slide-06 参照の edits 1 枚、名前 trial-）。AI 予算台帳の reserved / settled 行と sidecar の金額の一致（台帳は読むだけ）。visual-qa の判定（design-mood.md とスライドを渡す）
- やらないこと: 本番素材（E-031・E-032）、ios/ への取り込み、scripts/ai/ の変更

## 受入条件
- epics/E-030.md の「B. H-016 のマージ後」12 をそのまま使う。usd > 0 の settled 行は 2 件以内
- お試し画像の見た目は人の確認（human-gates に積む）

## 参照
- ~/Workspace/stamp-cruise-loop/state/design-mood.md、main の docs/slides/
- decisions.md: D-400・D-401 (asset PM)、D-100〜D-102 (PdM provisional) E-030、D-051 (PMO)、D-017（OpenAI はプリペイド）
- 1 回上限を超える見積もりは ask で PMO に spend 承認を求める

## 進め方
- 生成は 2 回まで。失敗しても再生成で枚数を増やさず、ask で PMO に返す
- お試し画像は assets/source/ に置かない（trial- は assets/work/ と evidence にだけ。リポジトリに入れるかは PMO 判断）

## ブランチと worktree
- 作業ブランチ: epic/E-030-trial（base は main）。コードの変更が無ければ push 不要で、loop の evidence/E-030-trial/ に結果を置く

## 返すもの（worker_done）
- 生成した 2 枚のパス、台帳の行（reserved / settled）と sidecar の金額、検査の出力、visual-qa の判定
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所
