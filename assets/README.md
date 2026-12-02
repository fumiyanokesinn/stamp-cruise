# 2D 素材の制作と取り込み

E-031（ハミー）・E-032（生物・背景）はこの手順を使う。仕様は loop worktree の `~/Workspace/stamp-cruise-loop/state/decisions.md` の D-100〜D-102（PdM provisional、E-030）と D-400・D-401（asset PM）。雰囲気の正本は `~/Workspace/stamp-cruise-loop/state/design-mood.md` と `docs/slides/slide-01.jpg`〜`slide-06.jpg`。制作前にガイドと画像を見る。

## 置き場所と命名

| 用途 | パス | 管理 |
| --- | --- | --- |
| 雛形 | `assets/prompts/<kind>.txt` | git に入れる |
| 生成直後・不採用 | `assets/work/` | git 管理外 |
| 採用画像と生成条件 | `assets/source/<kind>/<名前>.png` と `<名前>.json` | 両方 git に入れる |
| 取り込み用 | `assets/export/<kind>/<名前>.png` | PNG だけ |
| 生物の文言 | `assets/content/species-<接頭辞>.json`（接頭辞は `aquaris`・`sangorum`・`bubbleleaf`） | git に入れる |
| アセットカタログ | `<kind>-<名前>.imageset/` | E-001 マージ後の素材エピックで作る |

名前は `^[a-z][a-z0-9-]*$`。英小文字で始め、英小文字・数字・ハイフンだけを使う（例: `hammy/nod`、`background/aquaris`）。カタログ名は kind を含めるので kind 間で衝突しない。お試しは `trial-` で始め、本番素材と分ける。

| kind | 書き出し寸法（px） | 透過 |
| --- | --- | --- |
| hammy | 1024×1536 | 四隅の alpha が 8 以下、不透明画素の割合が 5〜95% |
| creature | 1024×1024 | 四隅の alpha が 8 以下、不透明画素の割合が 5〜95% |
| planet | 1024×1024 | 四隅の alpha が 8 以下、不透明画素の割合が 5〜95% |
| background | 1184×2560 | 全画素の alpha が 255 |

不透明画素は alpha ≥ 128 の画素。PNG のみ、単一スケール（@2x・@3x は作らない）、上限は長辺 3840px・8MiB（8,388,608 バイト、D-100 の 8MB）。拡大・トリミングはしない。ハミーはポーズ違いでも位置をそろえる。規定寸法より大きく、縦横比が整数比較で一致する source だけを縮小できる。小さい画像や比率違いは作り直す。

## 手順

リポジトリのルートで実行する。Deno と、縮小時の `/usr/bin/sips` が必要。本番生成には H-016 の `scripts/ai/image-openai` が必要。鍵は `scripts/ai/` の中だけで読む。費用は `scripts/ai/run` が台帳に予約・精算を記録する。

### 1. 生成

**注意:** `scripts/ai/image-openai`（H-016）が main に入る前は、`--generator` も `--dry-run` も付けずに generate を実行しない。`scripts/ai/run` が台帳に見積もり額を記録してから起動に失敗する。

まず dry-run で組み立てるコマンドを確認する。ファイルは作られない。

```sh
deno run --no-config --no-lock --allow-read assets/tools/generate.ts --kind creature --subject 'ミズクラゲ' --quality high --model gpt-image-2.5-sunburst --estimate-usd 1.00 --dry-run
```

H-016 マージ後のお試しは D-102 の 2 枚だけ。1 枚目は参照画像なしのミズクラゲ、2 枚目はスライド 6 を画風の参照にした宇宙背景。以下の各行は有料生成なので、確認のために繰り返さない。

```sh
deno run --no-config --no-lock --allow-read --allow-write --allow-run assets/tools/generate.ts --kind creature --subject 'ミズクラゲ' --quality high --model gpt-image-2.5-sunburst --estimate-usd 1.00
deno run --no-config --no-lock --allow-read --allow-write --allow-run assets/tools/generate.ts --kind background --subject '星、惑星、遠くの銀河が見える宇宙' --ref docs/slides/slide-06.jpg --quality high --model gpt-image-2.5-sunburst --estimate-usd 1.00
```

`--subject` は hammy ならポーズ、creature ならモチーフ、background なら場面。ハミーの別ポーズには採用済み画像を `--ref assets/source/hammy/nod.png` のように渡し、顔・体型・服をそろえる。参照は `docs/slides/` と `assets/source/` 内のみ。`..` を含むパスや、許可範囲外へ出るシンボリックリンクは生成前に拒否する。

成功時に表示される PNG パスと同名の JSON を確認する。作業中は `assets/work/.run-<乱数>/`、成功後は `assets/work/<kind>-<YYYYMMDD-HHMMSS>-<乱数 6 桁>.png` と `.json` になる。失敗時は途中のファイルを残さない。ただし中断（シグナル）では `assets/work/.run-*` が残ることがある（git 管理外。消してよい）。

`background` の雛形（`background-v3`）は、共通文に場面の語（室内・水槽・生き物・建物・宇宙・海・部屋など）を入れない。場面・色味・明るさは `--subject` に書き、書いたものだけを描く（文字・ロゴ・ハミー・ほかの被写体は入れない）。「深いネイビー〜群青」は奥行きと影に使う色で、場面全体の基調ではない。下 40% は UI のパネルが重なっても読める落ち着いた明るさと模様にする。`planet` の雛形（`planet-v1`）は、ガラス玉のように光る球体を 1 つだけ中央に描く（`--subject` は球体の見た目）。

### 2. 目視

生成 PNG を画像ビューアで開き、下の対応表とスライドを見て確認する。ハミーの顔・体型・服、自然な生物の形、背景色と光、文字・ロゴが無いことを確認する。透過素材は市松模様などの上で背景の抜けと余白を確認する。機械検査だけで見た目の採用は決めない。

### 3. 採用

次の行の `--work` の値を、生成時に表示された実在する PNG パスに置き換えて実行する（日時・乱数は例）。お試し背景の名前は `trial-space` にする。

```sh
deno run --no-config --no-lock --allow-read --allow-write assets/tools/adopt.ts --work assets/work/creature-20261201-120000-123456.png --name trial-jellyfish
```

画像と JSON が `assets/source/<kind>/` に移り、sidecar の `name` が入る。kind は sidecar から読み、同名は上書きしない。不採用は work に留める。

sidecar の項目は `kind`、`name`（採用前は null）、`prompt`（展開後の全文）、`template_id`、`model`、`size`（`WxH`）、`quality`、`background`（`transparent` または `opaque`）、`references`（repo 相対パスの配列）、`created_at`（ISO 8601）、`cost_usd`、`cost_source`（`reported` または `estimate`）。実費が報告されなければ見積もり額を記録する。初期見積もり 1.00 USD は高めの仮値で、お試しの usage を見て見直す。

### 4. 書き出し

```sh
deno run --no-config --no-lock --allow-read --allow-write --allow-run=/usr/bin/sips assets/tools/export.ts --assets assets
```

source の PNG をすべて export に書き出す。同じ寸法ならバイト列のまま、縮小が必要なら縦横比を保つ。画像検査に違反するものは書かず、最後に export 全体を検査する。再実行で内容が同じなら書き直さない。`--assets` に存在しないディレクトリ、またはディレクトリでないものを指定すると、何も作らず失敗する（終了コード 1）。

**注意:** 書き出しに失敗した source の前の export は残り、`check.ts`・`import.ts` はそれを PASS にする。書き出しが終了コード 0 になるまで取り込まない。

違反は `NG <path> <rule> <説明>` で出し、1 件でもあれば終了コード 1。書き出しの違反パスは `source/` で始まる（`source` 自体の違反は `source`）。最後の検査の違反パスは、検査コマンドと同じく `export/` からの相対パス。書き出しの違反の rule 名は検査の表と共通で、次の 2 つは書き出しだけが出す。

- `export-failed`: 書き出しの失敗（sips の失敗、書き込み先がシンボリックリンクなど）
- `read-failed`: `source/` 内のディレクトリを読めない

### 5. 検査

```sh
deno run --no-config --no-lock --allow-read assets/tools/check.ts --assets assets
```

終了コード 0 を確認してから素材を取り込む。検査の詳細は次節のとおり。

### 6. 取り込み

取り込みコマンドは下の引数カタログにだけ記載する。E-030 では `ios/` に対して実行しない。E-001 マージ後、E-031・E-032 が既存の `.xcassets` を指定して実行する。検査を先に通し、各画像を `<kind>-<名前>.imageset/{<kind>-<名前>.png, Contents.json}` にする。Contents.json は universal・単一スケール。既存の別 imageset・colorset・AppIcon は変えず、再実行で差分を作らない。

対象の imageset に上の 2 ファイル以外（`.DS_Store` を含む）があると、何も書かずに失敗する。`--assets` に存在しないディレクトリ、またはディレクトリでないものを指定した場合も、何も書かずに失敗する（終了コード 1）。

## 検査コマンド

場所は `assets/tools/check.ts`、引数は省略可能な `--assets <dir>`（既定: repo の `assets/`）。指定先の `export/` を再帰で見て、`source/` の画像と sidecar に突き合わせる。H-001 の `make verify-assets` がこのコマンドを呼ぶ。ネットワークと API キーを使わない。Deno の許可は read だけでよい。

終了コードは **0 = PASS／対象なし、それ以外 = FAIL**。内訳は 1 = 違反、2 = 使い方・内部の誤り（存在しない `--assets`、ディレクトリでない `--assets` を含む）。空なら `対象なし` と出す。違反は 1 行ずつ `NG <path> <rule> <説明>` を出す。

| rule（D-401） | 違反条件（値は D-100・D-101） |
| --- | --- |
| `not-png` | 拡張子が PNG でも中身が PNG でない、壊れている、対応形式でない（対応は 8bit・非インターレースの RGB/RGBA） |
| `corner-opaque` | hammy・creature・planet の四隅のどれかの alpha が 8 超（発光の裾の 1 画素で落とさないため。D-065） |
| `coverage` | hammy・creature・planet の alpha ≥ 128 の画素の割合が 5% 未満、または 95% 超 |
| `bg-translucent` | background に alpha < 255 の画素がある |
| `size-mismatch` | kind ごとの規定寸法と異なる |
| `too-large-bytes` | 8,388,608 バイト超 |
| `too-large-edge` | 長辺 3840px 超 |
| `bad-name` | export からの相対パスが `<kind>/<名前>.png` でない、kind が `assets/tools/lib/kinds.ts` の `KINDS` 以外、名前が `^[a-z][a-z0-9-]*$` に合わない |
| `extra-file` | PNG 以外のファイル、またはシンボリックリンク（拡張子の PNG 判定は大小文字を問わない） |
| `missing-source` | 対応する source の PNG または同名 JSON が無い |

`.DS_Store` だけは無視する。規定値ちょうどの容量・長辺・不透明画素割合は許容範囲内。

## 引数カタログ

各行は repo root で実行する 1 行の構文。`<…>` は実在する値に置き換え、`[…]` は省略可能（そのまま入力しない）。D-401 の引数名に合わせる。

```sh
deno run --no-config --no-lock --allow-read --allow-write --allow-run assets/tools/generate.ts --kind <kind> --subject <文> [--ref <path>]... [--quality high] [--model gpt-image-2.5-sunburst] [--estimate-usd 1.00] [--generator <path>] [--dry-run] [--root <dir>]
deno run --no-config --no-lock --allow-read --allow-write assets/tools/adopt.ts --work <assets/work/…png> --name <名前> [--root <dir>]
deno run --no-config --no-lock --allow-read --allow-write --allow-run=/usr/bin/sips assets/tools/export.ts [--assets <dir>]
deno run --no-config --no-lock --allow-read assets/tools/check.ts [--assets <dir>]
deno run --no-config --no-lock --allow-read --allow-write assets/tools/import.ts --catalog <既存のカタログ.xcassets> [--assets <dir>]
```

許可は必要な種類だけにする。生成はファイルの read/write と生成部起動の run。台帳の環境参照は起動先のスクリプトが行う。dry-run は read だけ。Deno 自身の env 許可は付けない。採用と取り込みは read/write、書き出しは read/write と sips の run、検査は read。ネットワークの許可は付けない。

`--ref` は複数回指定できる（生成部は最大 16 枚）。`--generator` はテスト用生成部への差し替えで、service は `openai-image-stub` になる。`--root` は assets と docs/slides の基準のテスト用差し替えで、`scripts/ai/run` は本物の repo のものを使う。`--root` は `--generator` か `--dry-run` と一緒のときだけ受け付ける。どちらも無ければ使い方の誤り（終了コード 2）で、`scripts/ai/run` を呼ばず、何も作らない。テストは HOME を一時ディレクトリにして本物の台帳に触れない。

## テスト

外部パッケージの追加なしで実行する。ツール実装の fixture・スタブによるテストはネットワークと API キーを使わない。

```sh
deno test --no-config --no-lock --allow-all assets/tools/
make verify-assets
make verify
```

H-001 前は `make verify-assets` の assets が SKIP になる場合がある。SKIP を PASS と報告しない。全体の結果は `artifacts/verify.log`、領域ごとの出力は `artifacts/verify-assets.log` などに記録される。

## 雛形と雰囲気ガイドの対応

以下の行番号は `~/Workspace/stamp-cruise-loop/state/design-mood.md`（2026-12-01 版）。雛形の各指示を引用し、必須項目ごとに対応させる。構図・透過検査の数値などガイドに無いものは決定事項を根拠にする。雛形は 1 行目が `id: <kind>-v<数値>`、2 行目が `---`、本文に `{{subject}}` がちょうど 1 回。文を変更したら id の v の数値を上げる。

### hammy

| 項目 | `prompts/hammy.txt` の文 | 根拠 |
| --- | --- | --- |
| 二足歩行のシュモクザメ | ハミーは二足歩行のシュモクザメ。 | 24 行 |
| 白い体 | 白い体。頭は白で、上側は白から淡い水色へのやわらかいグラデーション。首の後ろや肩に青い面を広げない。 | 24 行 |
| 離れた黒い目 | 横に離れた黒い目。 | 24 行 |
| 口と歯 | 少し開いた台形の口。口の中央に、同じ大きさの四角い前歯が 2 本、細いすき間を挟んで左右に並ぶ。 | 24 行 |
| 宇宙服 | 白・青・黄の宇宙服。 | 25 行 |
| 胸の星 | 胸に星。 | 25 行 |
| ヘルメット | 頭の上半分を覆う球形のガラスのドームのヘルメット。シュモクザメの頭の両端（目）はドームの外に出す。 | 25 行 |
| アンテナ | 先が黄色く光るアンテナ。 | 25 行 |
| バックパック | 黄色が主体の無地のバックパック。青い面や星の模様は付けない。星は胸の 1 つだけ。 | 25 行 |
| 無表情・性格 | 無表情・マイペース・好奇心旺盛・基本無言。かわいいが媚びない。表情で喜怒哀楽を大きく出さない。 | 26 行 |
| 絵柄・2D | ツヤのある柔らかい 3D レンダー風のイラストを、2D 画像として作る。 | 28 行 |
| ポーズ間の統一・参照 | ポーズ違いでも顔・体型・服を厳密にそろえる。参照画像がある場合はそれに合わせる。 | 28 行、参照手段は D-401 |
| ポーズの差し込み | ポーズ：`{{subject}}` | 27 行、D-401 |
| 背景透過 | 背景は透過にする。 | D-100 |
| 1 体・中央・四隅・余白 | 被写体を 1 体だけ中央に置き、四隅には何も描かず、周囲に余白を取る。四隅は完全に透明にし、不透明画素（アルファ値 128 以上）が全体の 5〜95% に収まる構図にする。 | Task E-030-2、D-100 |
| 文字・ロゴなし | 画像の中に文字・ロゴを入れない。 | E-030 受入条件 10 |

### creature

| 項目 | `prompts/creature.txt` の文 | 根拠 |
| --- | --- | --- |
| 実在のモチーフ | 実在の生物をモチーフにする。モチーフ：`{{subject}}` | 31 行、差し込みは D-401 |
| 自然な造形 | 自然な骨格・目・口・比率で描く。 | 31 行 |
| 少し不思議な適応 | 少しだけ不思議な適応（発光、結晶、透明、浮遊など）を加える。 | 31 行 |
| 簡略化 | 滑らかで程よく簡略化した 2D イラストにする。 | 32 行、2D は 3 行 |
| キャラクター化しない | キャラクター化しない。 | 30 行 |
| 既存作品に似せない | 既存作品に似せない。 | 32 行 |
| 避ける質感 | グロテスクな表現・リアルすぎる質感を避ける。 | 32 行 |
| 背景透過 | 背景は透過にする。 | 33 行、D-100 |
| 発光は被写体の内側だけ | 発光は被写体の内側だけにし、周囲の背景に光や色を残さない。 | D-065 |
| 1 体・中央・四隅・余白 | 被写体を 1 体だけ中央に置き、四隅には何も描かず、周囲に余白を取る。四隅は完全に透明にし、不透明画素（アルファ値 128 以上）が全体の 5〜95% に収まる構図にする。 | Task E-030-2、D-100 |
| 文字・ロゴなし | 画像の中に文字・ロゴを入れない。 | E-030 受入条件 10 |

### planet

| 項目 | `prompts/planet.txt` の文 | 根拠 |
| --- | --- | --- |
| 球体 1 つ・見た目の差し込み | 惑星として、ガラス玉のように光る球体を 1 つだけ描く。球体の見た目：`{{subject}}` | D-409 (4)、差し込みは D-401 |
| 中央・余白 | 球体を画像の中央に 1 つだけ置き、周囲に余白を取る。 | D-409 (4) |
| 背景透過 | 背景は透過にする。 | D-100 |
| 発光は球体の内側だけ | 発光は球体の内側だけにし、周囲の背景に光や色を残さない。 | D-065 |
| 四隅・不透明画素 | 四隅には何も描かず、完全に透明にする。不透明画素（アルファ値 128 以上）が全体の 5〜95% に収まる構図にする。 | D-100、D-409 (4) |
| 簡略化 | 滑らかで程よく簡略化した 2D イラストにする。 | design-mood 32 行、2D は 3 行 |
| 既存作品に似せない | 既存作品に似せない。 | design-mood 32 行 |
| 入れないもの | リング・衛星・ハミー・生物を入れない。 | D-409 (4) |
| 文字・ロゴなし | 画像の中に文字・ロゴを入れない。 | E-030 受入条件 10 |

### background

| 項目 | `prompts/background.txt` の文 | 根拠 |
| --- | --- | --- |
| 場面の差し込み | 場面：`{{subject}}` | D-401 |
| 場面だけを描く・雰囲気 | 場面・色味・明るさは上の 1 つだけに従い、描くのは上に書いたものだけにする。文字・ロゴ・ハミー・ほかの被写体は入れない。静かで温かい雰囲気の 2D イラストにする。 | 6 行、2D は 3 行、D-065、D-409 (3) |
| 奥行き・影の色 | 深いネイビー〜群青は、奥行きと影に使う色にする。場面全体の基調にはしない。 | 10 行、D-409 (3) |
| 真っ黒にしない | 真っ黒にはしない。 | 10 行 |
| シアン | シアンの光を使う。 | 11 行 |
| ゴールド | 差し色にゴールドを使う。 | 11 行 |
| 紫〜マゼンタ | 補助色に紫〜マゼンタを使う。 | 12 行 |
| 柔らかい発光 | 光は柔らかい発光とグローにする。 | 13 行 |
| 強いコントラスト・ネオンを避ける | 強いコントラストやネオンのギラつきは避ける。 | 13 行 |
| 下 40% | 画面の下 40% は、UI のパネルが重なっても読める落ち着いた明るさと模様にする。 | D-409 (3) |
| 縦長・全面不透明 | 縦長の画面の背景として、画面全体を不透明に塗る。全画素のアルファ値を 255 にし、透明な部分を残さない。 | Task E-030-2、D-100 |
| 文字・ロゴなし | 画像の中に文字・ロゴを入れない。 | E-030 受入条件 10 |

## ハミーの検査

ハミー 7 名の素材一式を検査する（D-403）。`check.ts` の検査とは別で、ネットワークと API キーを使わない。

```bash
deno run --no-config --no-lock --allow-read assets/tools/hammy_check.ts [--assets <dir>] [--progress <E-031.progress.md>] [--ledger <ai-ledger.jsonl 形式のファイル>]
```

終了コードは 0 = PASS、1 = 違反、2 = 使い方の誤り。違反は 1 行ずつ `NG <path> <rule> <説明>` を出す。`--progress` と `--ledger` は、両方渡したときだけ生成の記録を検査する。

| rule | 違反条件 |
| --- | --- |
| `file-set` | 7 名の PNG・sidecar・export の過不足、余計なファイル |
| `sidecar-keys` | sidecar の項目が決まりと違う |
| `sidecar-value` | sidecar の値が決まりと違う |
| `sidecar-refs` | sidecar の `references` が決まりと違う |
| `sidecar-prompt` | `prompt` に hammy 雛形の必須の文とポーズ語が無い |
| `reaction-bottom` | alpha ≥ 128 の外接矩形の下端の差が 32px 超 |
| `reaction-height` | 外接矩形の高さの差が、高さの最大の 15% 超 |
| `progress-rows` | `--progress` の `## 生成の記録` 節の表が決まりと違う、または行数が 28 超 |
| `progress-ledger` | `--progress` と `--ledger` が合わない |
| `progress-cost` | 採用の行の `settled usd` が、同名の sidecar の `cost_usd` と一致しない |

`reaction-bottom`・`reaction-height` は測った値を常に出力する。

## E-032 の検査

E-032 の素材一式（生物 18・惑星 3・背景 5）を検査する（D-409）。`check.ts` の検査とは別で、ネットワークと API キーを使わない。`hammy`・`trial-` で始まる名前は対象外。

```bash
deno run --no-config --no-lock --allow-read assets/tools/e032_check.ts [--assets <dir>] [--progress <E-032.progress.md>] [--ledger <ai-ledger.jsonl 形式のファイル>]
```

終了コードは 0 = PASS、1 = 違反、2 = 使い方の誤り。違反は 1 行ずつ `NG <path> <rule> <説明>` を出す。`file-set` が見るのは creature・background・planet の置き場だけ。置き場の中の `trial-` で始まるファイルは対象外で、`hammy` や新しい kind のフォルダは見ない。`--progress` と `--ledger` は両方渡したときだけ生成の記録を検査する（片方だけは終了コード 2）。どちらも渡さないと「progress 未検査（--progress と --ledger なし）」の行を出して、生成の記録は見ない。

| rule | 違反条件 |
| --- | --- |
| `file-set` | 26 枚の PNG・sidecar・export の過不足、余計なファイル |
| `sidecar-keys` | sidecar の項目が決まりと違う |
| `sidecar-value` | sidecar の `kind`・`name`・`size`・`background`・`model`・`quality` などの値が決まりと違う |
| `sidecar-template` | `template_id` が決まりと違う（planet は `planet-v1`、creature・background は `<kind>-v<n>` で n ≥ 2）、または同じ kind の中で混在している |
| `sidecar-prompt` | `prompt` に、kind ごとの固定の必須の語句（creature・background は E-030 の MUST の語句と「画像の中に文字・ロゴを入れない」など、planet は「ガラス玉」「発光は球体の内側だけ」など）が無い。creature は向きの語（D-409 (5)）も見る |
| `progress-rows` | `--progress` の `## 生成の記録` 節の表が決まりと違う、行数が 100 超、同じ call が複数行、または採用が対象ごとに 1 行でない |
| `progress-ledger` | `--progress` と `--ledger` の reserved・settled・時刻が合わない |
| `progress-cost` | 採用の行の `settled usd` が、同名の sidecar の `cost_usd` と一致しない |

`sidecar-prompt` は雛形ファイルを読まず、検査の中の固定の語句の一覧と突き合わせる。雛形の文を変えても落ちない。必須の語句そのものを変えるときは `e032_check.ts` の一覧と、すでに採用した素材の sidecar を合わせて直す。

## 生物の文言の検査

`assets/content/species-*.json` の 18 種の文言を検査する（D-124・D-409 (5)）。`check.ts`・`e032_check.ts` とは別で、ネットワークと API キーを使わない。

```bash
deno run --no-config --no-lock --allow-read assets/tools/species_check.ts [--content <dir>]
```

終了コードは 0 = PASS（`PASS 18` を出す）、1 = 違反、2 = 使い方の誤り。違反は 1 行ずつ `NG <path> <rule> <説明>` を出す。引数は `--content` だけ（既定は repo の `assets/content`）。それ以外を渡すと終了コード 2。PNG の存在は `e032_check.ts` が見る。

| rule | 違反条件 |
| --- | --- |
| `file` | `species-<接頭辞>.json` が無い、または JSON 配列でない |
| `count` | 惑星ごとの件数が決まり（aquaris 5・sangorum 6・bubbleleaf 7）と違う |
| `keys` | 項目が `asset`・`number`・`rarity`・`display_name`・`habitat`・`size`・`description` と違う、または型が違う |
| `number` | 1〜18 の範囲外、重複、昇順でない、位置と合わない、欠番がある |
| `rarity` | `common`・`rare`・`super_rare` 以外、または通常 → レア → 超レアの順でない |
| `rarity-count` | 惑星ごとの通常・レア・超レアの件数が決まり（3・1・1／4・1・1／4・2・1）と違う |
| `asset` | `creature-<接頭辞>-<モチーフ>` の形・位置と合わない、または重複 |
| `habitat` | 生息地の名前が惑星と違う |
| `size` | 「約 N cm」「約 N m」の形でない |
| `display-name` | カタカナ 3〜10 文字でない、標準和名などの禁止語を含む、または重複 |
| `description` | 40〜80 文字・2 文以内・文末「です。」「ます。」でない、標準和名や性格・感情・セリフを示す語を含む |

## 音の検査

効果音（CAF）と BGM（M4A）の形式・長さ・音量・ライセンスを検査する（D-146・D-420）。macOS の `afinfo`・`afconvert` を使う。ネットワークは使わない。

```bash
deno run --no-config --no-lock --no-prompt --no-remote --allow-read --allow-write --allow-run=afinfo,afconvert --allow-env assets/tools/audio_check.ts [--assets <dir>] [--only <format|volume|license|file-set>...] [--files <path>...]
```

- `--assets`: 既定は repo の `assets/`。`<assets>/audio/` の file-set・format・size・duration・volume（peak・rms・lead-silence）・license を全部検査する。`audio/` が無ければ `NG assets/audio file-set ...`
- `--files`: 個別のファイルだけを format・size・duration・volume で検査する下見用。種類は拡張子（.caf＝効果音、.m4a＝BGM）、長さの範囲は名前（stamp・alldone・arrival・discovery・tap・lounge・voyage）で決まる
- `--only`: 検査の群を絞る（`format`＝format・size・duration、`volume`＝peak・rms・lead-silence、`license`＝license-*、`file-set`）
- 出力は 1 行 1 件。`MEASURE <path> duration_s=… peak_dbfs=…`（違反が無くても常に出す）、違反は `NG <path> <rule> <説明>`、最後に `PASS` か `FAIL <件数>`。終了コードは 0 = PASS、1 = 違反、2 = 使い方の誤り
