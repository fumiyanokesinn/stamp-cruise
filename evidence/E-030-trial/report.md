# E-030-trial お試し生成の結果（asset PM、2026-12-02）

ブランチ epic/E-030-trial（main c60262e、コード変更なし）。生成は 2 回で停止。再生成はしていない。

## 生成した 2 枚（D-102）

| 名前 | kind | 経路 | 寸法 | work の元パス | source（採用済み・git 管理外の worktree 内） |
| --- | --- | --- | --- | --- | --- |
| trial-jellyfish | creature（透過） | generations（参照なし） | 1024x1024 | assets/work/creature-20261201-233609-703711.png | assets/source/creature/trial-jellyfish.png |
| trial-space | background（不透明） | edits（参照 docs/slides/slide-06.jpg） | 1184x2560 | assets/work/background-20261201-233708-333620.png | assets/source/background/trial-space.png |

同じファイルをこのディレクトリに置いた（sidecar の .json 付き）。creature-checker.png は透過を市松に合成した確認用。

## 台帳（読むだけ）と sidecar の金額

ledger-excerpt.jsonl に 4 行（service openai-image、reserved 1.0 → settled の対 × 2）。

- call b717d755e675: reserved 1.0 → settled 0.053755 rc=0 ／ sidecar creature cost_usd 0.053755 cost_source reported → 一致
- call 99c89ec272d2: reserved 1.0 → settled 0.052595 rc=0 ／ sidecar background cost_usd 0.052595 cost_source reported → 一致
- usd > 0 の settled 行は 2 件（上限 2 件以内）。合計 0.10635 USD
- usage から手計算して一致: creature (215×5 + 1756×30)/1e6、background (225×5 + 1450×8 + 1329×30)/1e6
- 見積もり 1.00 USD は実費の約 19 倍（高い仮値）。config/ai-budget.json の per_call_usd 1000 以内なので spend 承認は不要だった

## パイプラインの出力

```
adopt creature   rc=0 → assets/source/creature/trial-jellyfish.png
adopt background rc=0 → assets/source/background/trial-space.png
export           rc=1
  NG source/creature/trial-jellyfish.png corner-opaque 四隅は alpha 0 が必要です
check (export に background だけ書かれた状態) PASS 1 rc=0
export 再実行    rc=1（同じ NG）
```

creature の画素計測: RGBA、alpha≥128 が 20.6%、alpha=0 が 72.5%（5〜95% の範囲内）。四隅の alpha は 0・0・0・1。右下の 1 画素の alpha が 1（外側の発光の裾が四隅に残った）ため、D-100 の「四隅が alpha 0」で落ちる。透過自体は効いている。

## visual-qa の判定（design-mood.md・slide-01・slide-06 を渡した）

- creature: 透過 PASS（市松合成で被写体の周りが抜けている）、文字・ロゴ PASS、形と質感 PASS（実在のミズクラゲ、キャラクター化なし、リアルすぎず）。補助色の紫〜マゼンタはごく弱い
- background: 文字・ロゴ PASS（縮小表示での確認。原寸は人）、色と光 PASS（ネイビー〜群青、シアン・ゴールド・紫、真っ黒でない）
- background: 場面 FAIL。「星、惑星、遠くの銀河が見える宇宙」を頼んだが、宇宙は上 1/3 だけで、下はラウンジ室内、両脇は円柱水槽とサンゴ、中段はクジラ・マンタ・魚群・クラゲ、遠景は宇宙ステーションと都市。background 雛形の「宇宙・水中・ラウンジの場面に合わせて、夜の水族館のような」が入っているため。生き物が描き込まれているので、前に重ねる creature と混同する
- 「やらないこと」に触れる要素は無い

## 人の確認が要るもの（human-gates に積む案）

- お試し 2 枚の見た目（creature の発光の外周が背景に重ねたとき硬く見えないか、色味が背景に埋もれないか）
- background を宇宙だけに作り直すか、ラウンジ風の画として別の用途に回すか
- background の原寸で文字のようなものが遠景に紛れていないか

## E-031・E-032 への申し送り

- 雛形 `assets/prompts/creature.txt`: 「四隅は完全に透明」と書いても外側の発光の裾が四隅に弱い alpha で残る。発光表現を付けるときは、周囲の余白と「発光は被写体の内側だけ」を雛形に足すか、check の四隅の判定を閾値付きにするかを PdM が決める（D-100）
- 雛形 `assets/prompts/background.txt`: kind が background のとき、subject の場面指定が雛形の「宇宙・水中・ラウンジの場面に合わせて、夜の水族館のような」に引っ張られて室内・生き物が入る。sc-spec-1.1 の背景雛形の見直し（README にも注意あり）の根拠になる
- 実費は 1 枚約 0.053 USD（high、1024x1024／1184x2560）。見積もり既定 1.00 は下げてよい（PMO 判断）

## 検査コマンド（H-001 への仕様。E-030 の返却と同じ）

`deno run --no-config --no-lock --allow-read assets/tools/check.ts [--assets <dir>]`。終了コード 0 = PASS／対象なし、1 = 違反、2 = 使い方・内部の誤り（0 以外は FAIL）。ネットワークと API キーを使わない。
