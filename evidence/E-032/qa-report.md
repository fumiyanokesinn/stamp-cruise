# E-032 QA の報告

**判定: FAIL。必ず直すものは 5 件。**

- 調べた SHA: d33d4688a7d840f4b1c1b30ccde5d8a875256556
- QA のブランチ: qa/E-032-d33d4688（push 済み。HEAD は f54a9459ed5a8bf809970483f60136aa6c56ba14）
- main: 668737800219cc3fa08098af80d896faa5e18eab。判定の直前に確かめ、取り込み済みだった

## 必ず直すもの（5 件）

画像の場所は `assets/export/creature/`。元の画像は `assets/source/creature/`。

1. **カニ（sangorum-crab.png、条件 6）**: 歩く脚が左に 4 本、右に 3 本しか見えない。指示文は 8 本。顔も手前を向いているので、作り直すときに右へ向ける。確かめ方: `sheets/crab-right.png`
2. **浮遊貝（bubbleleaf-shell.png、条件 6）**: 貝なのに、頭の横（x697 y684）に魚のような大きな目がある。判定役は「人が簡略化と認めるなら取り下げてよい」と書いた。確かめ方: `sheets/creature-bubbleleaf-shell-0a1440.png`
3. **ウミウシ（sangorum-nudibranch.png、条件 6）**: 突起の先の光が、体の輪郭の外へにじむ（x388 y343、x535 y303）。確かめ方: `sheets/nudibranch.png`
4. **エビ（aquaris-shrimp.png、条件 6）**: 毛・斑点・ギザギザが細かく、「リアルすぎる質感」と判定された。判定役の確信度は中。確かめ方: `sheets/shrimp.png`
5. **実装側の受入テスト（assets/tools/acceptance/E-032_acceptance_test.ts:11-18）**: 後の正しい変更で `make verify-assets` が落ちる。雛形（画像を作る指示文）の全文と、素材の種類のフォルダを、今の形に固定しているため。D-092 に合わない。Claude と Codex の反証役が、どちらも「指摘は正しい」とした
   - 再現 1: assets をコピーし、`prompts/creature.txt` に 1 文足して id を creature-v3 にする。`e032_check.ts --assets <コピー> --prompts <コピー>/prompts` を実行すると、違反が 18 件出る
   - 再現 2: コピーに `source/decoration/` を足して同じ検査を実行すると、「余計なファイルです」で落ちる
   - 出力: `sc-spec-1.1.txt`

## 条件ごとの結果

- 条件 1（ファイル一覧）: 合格。`files.txt`
- 条件 2（sidecar）: 合格
- 条件 3（費用）: 合格。表 37 行、台帳 37 回、採用 26 枚の金額が一致。合計 2.082247 USD。`ledger-check.txt`
- 条件 4（種の文言）: 合格。レア度は docs/spec.md 117〜119 行とも一致
- 条件 5（実在名）: 合格。検索は記録があることだけを確かめ、やり直していない
- 条件 6（生物の見た目）: **不合格**。18 枚のうち 4 枚
- 条件 7（生物の一覧）: 違反なし
- 条件 8（背景）: 違反なし
- 条件 9（惑星）: 違反なし
- 条件 10（変更の範囲）: 範囲の外の変更は無い。`diff-scope.txt`。必ず直すもの 5 のファイルは範囲の中にある
- 条件 11（make verify 全体）: 未確認（D-091）。回したのは verify-static と verify-assets
- 条件 12（user の確認）: 未確認

## 検証の末尾（f54a945）

```
ok | 191 passed | 0 failed
PASS 33
RESULT assets PASS
harness self-test: ok
RESULT static PASS
```

全文の末尾は `verify.log`。壊したデータ 20 通りのうち 19 通りを受入テストが見つけた。残る 1 つ（余計な PNG）は、後で素材が増えても落ちないように、わざと見ない。結果は `mutations.txt`。

## 見送ってよい指摘（orca-review の軽い指摘 6 件）

- logic-1.1: 台帳の「予約」の検査を外しても、落ちるテストが無い（e032_check_test.ts:478）
- logic-1.2: README の bad-name の説明が「kind が 3 種」のまま（README.md:114）
- logic-1.3: README の「版を上げて作り直す」が、planet では成り立たない（README.md:266）
- security-1.1: テストが検査を `--allow-all` で動かす（e032_check_test.ts:552）
- sc-negative-1.1: 台帳にあって表に無い生成を、検査が見つけない（e032_check.ts:465）
- sc-negative-1.2: 必ず直すもの 5 と同じ場所の話

## 人の確認が要るもの

生物 18 種・背景 5 枚・惑星 3 つの見た目と、種名・説明文の全部。判定役が特に挙げた点は `visual-qa.md` の「人の確認に回すもの」。

## 決まりから外れたこと

反証役を Claude で起動する決まり（D-051）なのに、指定を忘れて Codex で 1 回起動した。終わりを待ち、Claude でやり直した。判定には Claude の結果を使った。
