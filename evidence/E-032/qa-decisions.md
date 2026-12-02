# E-032 QA の記録（D-090 により decisions.md には書かない）

判定: FAIL（条件 6 の見た目 4 枚と、orca-review の must 1 件）。対象 d33d4688a7d840f4b1c1b30ccde5d8a875256556。受入テストは qa/E-032-d33d4688。

- テストを足す前の状態: verify-static・verify-assets とも PASS（183 件、画像 33 枚）。足した後（b40bfe9）も PASS（191 件）。全体は CI で確認（D-091）
- 受入テストは実装の e032_check・species_check・lib/png・kinds を import しない
- 受入テストの直し 3 回: 最初の版（b40bfe9）は素材の種類のフォルダとファイルの集合を固定していた。後で素材が増えると落ちるので外した（defc368、2856b03、f54a945）。「余計なファイルが無い」は最初の版の合格を一回限りの証拠とする（E-032_qa_acceptance_test.full.ts.txt）
- 壊したデータの試験: 最初の版は 20 通りを全部見つけた。最後の版は 19 通り。残る 1 つ（余計な PNG）は、わざと見ない
- 条件 3: 台帳は Read で読み、49〜122 行の call・時刻・金額を書き写して照合した（excerpt.py）。表 37 行・台帳 37 回・採用 26 件が一致、確定の合計 2.082247 USD。書き写しなので、台帳のファイルそのものを読むプログラムでは照合していない
- 条件 10: 変更したファイルは全部、決められた場所の中。既存テストの差分は読んだ。planet の追加と雛形の版の変更だけで、確認を弱めた所は見つからなかった
- 条件 11（F-0558）: 未確認。条件 12（F-0580）: 未確認
- progress の「生成の註」（見た目の自己評価）は、表を読むときに目に入った。判定には使っていない。使ったのは、費用の表と、実在名の検索の記録があることだけ。検索はやり直していない
- この QA で決まりから外れたこと: 反証役の起動で --agent claude を付け忘れ、Codex で起動した（D-051）。止めるとレビューのツールが先へ進めないので終わりを待ち、Claude でやり直した（--ids sc-spec-1.1 --agent claude）。判定には Claude の結果を使う
- scripts/audit/__pycache__/ は検証の後に現れた git 管理外のフォルダ。コミットしていない

## orca-review（run 20261202-150855、5 観点は Claude）
- must 1 件: sc-spec-1.1。実装側の E-032_acceptance_test.ts が、今の雛形の全行と素材の種類に依存する。QA がコピーで再現した（雛形に 1 文足すと違反 18 件、種類のフォルダを足すと違反）
- imo 6 件: logic-1.1〜1.3、security-1.1、sc-negative-1.1・1.2
- 反証の結果: Codex（round 2）・Claude（round 3）とも upheld。採否の記録（decide）と gate は回していない（QA は修正しない。must が残れば gate を待たずに FAIL）
- D-092 (1) の原文は「特定の Mac・コミットに依存する受入テスト」。「台帳」は QA の brief の言葉で、D-092 には無い（Claude の反証役の指摘）
- 最終版（f54a945。C9 の総数の固定も外した）で verify-static・verify-assets とも PASS（191 件、画像 33 枚）。main は 6687378 で取り込み済み
- 見た目の判定の詳細: visual-qa.md。確認に使った一覧画像: sheets/
- レア度と番号の正解は docs/spec.md 117〜119 行（05）で確認した。QA のテストと一致
- 決定が loop に入った時刻（decisions.md の git log）: D-124 は 09:03、D-409 は 13:44、D-413 は 14:41。最初の生成は 13:46
- 一回限りの検査の出力: files.txt・diff-scope.txt・ledger-check.txt・mutations.txt・sc-spec-1.1.txt
