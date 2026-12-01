# E-030 QA 証拠（2026-12-02、QA PM）

- 対象: epic/E-030 bd5a756b26bf3a8d0ca88957c81b5093f5a3fe7e（git rev-parse で一致を確認）
- QA ブランチ: qa/E-030-bd5a756b HEAD cda4be0（受入テスト `assets/tools/acceptance/E-030_acceptance_test.ts`、44 件）
- deno-test.txt: `deno test --no-config --no-lock --no-remote --allow-all assets/tools/` → 118 passed / 0 failed（実装のテスト 74 + 受入 44、HEAD cda4be0）
- verify.log: 受入テスト commit 49e05c7 での `make verify`（以後の 2e07d87・cda4be0 は make verify が回さない受入テストだけの変更） → VERIFY: PASS。static/db/core/app/e2e PASS、functions SKIP（supabase/functions なし）、assets SKIP（H-001 前。受入条件 11 で許容）
- verify-baseline-summary.txt: 着手前の `make verify`（同じ結果）
- 受入テストは生成部をスタブ（一時ディレクトリ）に差し替え、HOME を一時ディレクトリにして本物の台帳に触れない。ネットワークと API キーを使わない

## 受入条件ごと
- F-0100（条件 1）: decisions.md の D-400 に引数・PNG 出力・COST_USD 最終行・終了コードがある（テスト C1）。D-400 の loop commit 45c0bd7 は 2026-12-01 22:05:37、最初のメンバー commit 3de6910 は 22:10:59 で、メンバー起動前に書かれている
- F-0101（条件 2）: kind 3 種でスタブが D-100 の寸法・透過を受ける。dry-run のコマンド行が `scripts/ai/run --service openai-image --estimate-usd 1.00 -- scripts/ai/image-openai …`。D-050 の検証: assets/ に URL・鍵名 0 件（テスト）、差分が assets/ の中だけは diff-scope.txt（origin/main...bd5a756b を一回限りで記録）
- F-0102（条件 3）: 参照 0 枚・2 枚の受け渡しと sidecar、範囲外 5 種（外部の絶対パス・`..` 2 種・外を指すシンボリックリンク・許可外ディレクトリ）でスタブ未呼び出し・台帳未予約
- F-0103（条件 4）: スタブ失敗 3 種（終了コード 13 で PNG あり／PNG なし／中身が PNG でない）で 0 以外、work・source が空（ドットファイル含む）
- F-0104（条件 5）: (a)〜(j) を各 1 件ずつ（b は四隅と hammy、c は両側、h は 4 種、j は 2 種）。NG 行のパスと rule を確認
- F-0105（条件 6）: 正常 3 枚で 0、export 無し・空で 0 と「対象なし」。--allow-read だけで実行
- F-0106（条件 7）: git check-ignore、同じ秒に 4 並列生成して 4 組、sidecar 12 キーの値、採用で source へ移動、採用後の sidecar は採用前と name 以外一致、同名の採用は上書きしない、COST_USD なしは estimate
- F-0107（条件 8）: 2 倍の hammy・creature を縮小（sips で寸法確認）、検査 PASS、一時 git リポジトリで再実行の差分なし、比率違い・小さい source は FAIL で export なし、書き出し後の検査で違反を検出
- F-0108（条件 9）: 一時カタログに 3 imageset、既存 imageset・colorset・AppIcon のハッシュ不変、再実行で不変、actool 成功、assetutil で名前を確認。ios/ の差分なし（diff-scope.txt）
- F-0109（条件 10）: 生成部に渡る最終プロンプトに必須項目と「画像の中に文字・ロゴを入れない」。README の対応表の行番号を design-mood.md（2026-12-01 版）と目視で照合（24〜28・30〜33・10〜13 行が一致）
- F-0110（条件 11）: make verify に FAIL 行なし、scripts/verify/・scripts/ai/・ios/ の差分なし（diff-scope.txt）、Deno の標準と node: 組み込みだけで --no-remote で動く
- F-0111（条件 12）: E-030-trial に分離。対象外
- F-0112（条件 13）: assets/README.md の「検査コマンド」節に名前・引数・終了コード・ネットワーク不使用があることは確認。asset PM の worker_done 本文は QA に渡されていないので未確認（passes を更新しない）

## orca-review（1 巡、run 20261201-234458、Claude）
- 観点 logic・security・sc-spec・sc-principles・sc-negative すべて approve。must 1 件（sc-negative-1.1、QA の受入テストが固定 SHA に依存）は反証で downgraded。QA のテストを直した。orca-review の記録は 2e07d87 だが、最終的には差分範囲の検査を恒久テストから外し diff-scope.txt に移した（cda4be0）。C10 は背景の雛形に「深いネイビー〜群青」を求めるので、E-032 でアクアリス用に雛形を改版するときはこのテストも見直す
- imo 7 件: 修正 1（logic-1.2、同上）、見送り 5（README の取り込み担当の記述が D-118・D-119 と食い違う／docs/architecture.md が USDZ のまま／background 雛形の場面の書き方／8MiB 境界テストなし／export と source の一致を検査しない）、却下 1（C1 が loop 不在で ignore）
