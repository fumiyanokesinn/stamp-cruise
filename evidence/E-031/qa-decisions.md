# E-031 QA の記録（D-090 により decisions.md には書かない）

判定: PASS。対象 f8631a5ca43fc1c73857049d9977014e38fe9939、受入テストは qa/E-031-f8631a5c。

- 条件 3 は ~/.local/state/stamp-cruise/ の実台帳を読むだけで照合した。ledger-excerpt.jsonl・hammy_check.out（実装 PM の写し）は判定に使っていない。E-031 の作業場所から呼んだ call が全部表にあることも見た
- 条件 4 の 15% は分母が決まっていないので、小さいほうの高さで割る厳しいほうで判定した（2.05%）
- 条件 7 の既存ファイルの変更は D-065・D-089・D-403・D-404 の範囲で判定した
- 条件 8（F-0507）は未確認。verify-static と verify-assets だけ実行し PASS。全体は PR の CI で確認（D-091、PMO の判断 A）。passes は false のまま。CI に assets の job は無いので、assets の結果はここの verify.log だけ
- 受入テストの失敗と修正: 最初の版は、未コミットの間だけ verify-assets が通った。コミット後、検索する禁止文字列を直接書いていたため E-030 の受入テストが FAIL した。受入テスト側を直した（製品コードは変えていない）。ほかに、マージ後に必ず落ちる比較も直した
- 受入テストは、データを壊すと落ちることを全条件（1・2・3・4・7 と透過）で試した
- 条件 3 のテストは、この Mac の台帳と loop の progress を読む。無いと落ちる
- この QA は progress の表を読む途中で、実装 PM の最終報告の要点も目に入った。判定は自分の検査と visual-qa（経緯を渡していない）で出した
- orca-review（run 20261202-131526、Claude、D-051）: 5 観点とも approve、must 0、imo 13。修正はしていない

## imo 13 件の要約（判定に使っていない）
- background-v2 の共通文に「室内・水槽・生き物・建物」が残り、D-065 (3) と README の言い方に合わない。E-032 のラウンジの生成に影響しうる（logic-1.1、sc-spec-1.1）
- hammy_check.ts の弱い点: ポーズ語、値、call の重複、時刻、片方向の照合、export と source の対応（logic-1.2〜1.4、sc-spec-1.2、sc-negative-1.2・1.3・1.5）。受入テストはポーズ語・call の重複・時刻・両方向・export の一致を見ている。model・quality の値は見ていない
- 雛形を変えると hammy_check が古い sidecar を違反にする（logic-1.5、sc-negative-1.4）
- README の「id: <kind>-v1」が古い（logic-1.6）
- hammy_check は make verify-assets で実物に対して走らない（sc-negative-1.1）。受入テストが実物を見る

## 追記: 受入テストの整理（D-092）

- 外したテスト: 条件 2 の「生成時の雛形との照合」、条件 3（台帳と progress）、条件 7（変更の範囲）。コードの全体は E-031_acceptance_test.full.ts.txt（5ca5666 の版）、結果は acceptance.txt（8 件 PASS）
- 残したテスト: 画像・sidecar・検査コマンドだけで判定できる 5 件（条件 1・2・4 と透過）
- 条件 2 の雛形との比較は、「ポーズの行以外の prompt と template_id が 7 枚で同じ」という確認に置きかえた。prompt・template_id・ポーズ・参照・必須項目を壊すと落ちることを試した
- 最新の main（22980ae）を取り込んだ 573b998 で verify-static と verify-assets が PASS（verify-573b998.log、140 件）。全体は CI で確認。verify.log は 5ca5666 の結果
- 上に書いた「条件 3 のテストは、この Mac の台帳と loop の progress を読む」は、外したテストの話になった
