# E-005 再 QA 報告（対象 15bdc1421751c26a12f38253ca9bd729d43c91ac）

判定: PASS（機械で確かめられる受入条件 2〜8・10 が全部テストで確認でき、orca-review の must 0）。受入条件 1 の実値 grep と 9 は未確認（人の確認）。

- QA ブランチ: qa/E-005-15bdc142 HEAD 637bc2bf9beb3a116d03af7616f1eacb8db27c75（push 済み）
  - 前回 QA の受入テスト（qa/E-005-fb201760 の 27a862b・eee47de）を cherry-pick し、中身を読んで妥当と判断
  - 足したテスト: STAMPCRUISE_STATE_DIR 無しでは記録が HOME の下でリポジトリの写しにファイルが増えない（AC7）／プロファイルに UDID が無い端末は失敗・他は入る・0 以外（AC5）／今の本物の human-gates.md の写し（読み取りだけ）に 2 回動かして待ち一覧に 1 件だけ・消えるのは「（なし）」だけ（AC8）
- 実行した場所・条件: STAMPCRUISE_TEAM_ID 未設定、ios/signing.local なし（Team ID の無い環境）

## make verify（artifacts/verify.log。再実行なし）

```
RESULT static PASS
RESULT db PASS
RESULT functions SKIP supabase/functions なし
RESULT core PASS
RESULT app PASS tests: result=Passed total=3 passed=3 failed=0 skipped=0 expected_failures=0
RESULT e2e PASS 2 screenshots
RESULT assets SKIP assets/export/*.usdz なし
```

## ios/tools/test.sh（evidence/E-005/ios-tools-test.txt）

`ok | 140 passed | 0 failed`（実装 111 + 受入 29。deno check・deno fmt --check 込み）。make verify は ios/tools のテストを回さない（組み込みは H-018）。

## 受入条件ごと

1. F-0400 未確認（passes: false のまま）。この Mac に Team ID が無く（Xcode の Apple ID 未ログイン）、Apple ID の値も不明。代わりに確かめたこと:
   - この Mac で devicectl が見えた実機 1 台の identifier・UDID・シリアル・端末名・ホスト名（7 パターン）を `git grep -F -f`（値は argv・ログに出さず件数だけ）→ HEAD・origin/main・origin/epic/E-005・loop・origin/loop・loop の作業ツリーで 0 件。evidence も 0 件
   - 差分の形の走査（`DEVELOPMENT_TEAM=` 10 桁・UDID 形・メールアドレス形）→ 作り物の値（TESTTEAM01・00000000-…・example.com/invalid）だけ
   - `.gitignore:15 ios/signing.local`、`.gitignore:4 ios/build/`（ビルド物の embedded.mobileprovision も入らない）
   - 9(a) の後に本人が実行: `git grep -F -c <Team ID> origin/main` と loop で `git grep -F -c <Team ID> origin/loop`、Apple ID でも同じ（0 件なら F-0400 PASS）
2. F-0401 PASS。受入テスト＋本物の入口 `ios/tools/install-devices` を Team ID なしで実行 → 手順を出して exit 2（evidence/E-005/real-no-team-id.txt）。Makefile に install-devices の行が無い（H-018 未マージ）ので make 経由は未確認。H-018 の後に `make install-devices` で確かめ直す
3. F-0402 PASS。受入テスト（空の一覧・使えない端末だけ → ビルド 0 回・0 以外）。本物の devicectl でもロック中の実機 1 台 → 除外の理由 1 行と「iPhone が見つかりません…」で exit 3（ビルド系は /usr/bin/false、evidence/E-005/real-devicectl-no-device.txt）
4. F-0403 PASS。一覧 4 種（0 台・ケーブル 1・Wi-Fi 1＋使えない 1・iPhone 以外を含む）、ロック・未ペアリング・デベロッパモード OFF の理由、DEVICES= の絞り込み
5. F-0404 PASS（スタブ）。xcodebuild の引数（Release・generic/platform=iOS・-allowProvisioningUpdates・-allowProvisioningDeviceRegistration・DEVELOPMENT_TEAM・CODE_SIGN_STYLE=Automatic・CODE_SIGNING_ALLOWED=YES）、端末ごとの成否、1 台失敗・ビルド失敗・プロファイル未登録で 0 以外、成功した端末の記録は残る。-project/-scheme/.app のパスは ios/project.yml と一致
6. F-0405 PASS。Team ID なしで make verify の app・e2e PASS。差分に ios/project.yml の変更なし
7. F-0406 PASS。前日の前・ちょうど・1 秒後・期限切れ（--now と STAMPCRUISE_NOW）、入れ直しで上書き、既定の置き場所が HOME の下
8. F-0407 PASS。loop の写し（origin は一時の bare リポジトリ、本物の commit.sh）で 2 回動いて 1 件・1 コミット、2 機種で 2 件、端末名・UDID・Team ID・Apple ID 無し。本物の loop の human-gates は変わっていない
9. F-0408 未確認（人の確認）。いまの human-gates の待ち一覧に 9(a)〜(d) は積まれていない → PMO が積む
10. F-0405 PASS（上の make verify）

## orca-review（run 20261202-063623、1 巡、修正なし）

logic・security・sc-spec・sc-principles・sc-negative すべて approve、must 0、imo 5（採否は未記録。QA は 1 巡のみ）:
- logic-1.1 切断中の端末で devicectl が transportType を出さない場合、理由が「切断」でなく「接続方法が対象外（値なし）」になる（実機の JSON の形は推定）
- logic-1.2 / sc-negative-1.3 Xcode がまだ有効なキャッシュ済みプロファイルを再利用すると、入れ直しても ExpirationDate が延びない。ツールは同じ期限・24 時間以内の期限でも警告しない → 期限が同じだと重複判定で新しいリマインドも出ず、7 日目に黙って起動しなくなる恐れ（実機で確かめる）
- sc-negative-1.1 signing.json の端末記録を消す経路が無い（端末を替えると古い端末の入れ直しを積み続ける）
- sc-negative-1.2 check.ts が commit.sh のロックの外で human-gates.md 全体を書き戻す（同じ worktree の書きかけを巻き込みうる）

## 人の確認（未確認）

- 9(a) Xcode に Apple ID でログインし Team ID を置く → その値で上の 1 の git grep
- 9(b) iPhone 13 と iPhone 14 をケーブルでつなぎ、信頼・デベロッパモード ON
- 9(c) `make install-devices`（H-018 前は `ios/tools/install-devices`）で 2 台に入り、開発元を信頼して起動できる。generic/platform=iOS のビルドで端末が Personal Team に登録されるか（されなければ「プロファイルに未登録」）
- 9(d) 2 回目以降に同じ Wi-Fi で無線のまま入る
- 入れ直しで署名の期限が実際に延びるか（logic-1.2）

## ハーネスが手順どおりに動かなかった箇所

- orca-review の sc-negative のレビュー役が起動に失敗（agent_not_in_foreground）。Orca の案内の `worker-start --retry-of` で 1 回だけ再起動して報告を得た（orca-review スキルは「再実行せず本人に伝える」）。`orca-review status` は sc-negative を「未起動」と表示したまま。失敗した側の端末が残っている
- bash-guard が `security find-certificate`（Team ID の有無を数えるだけの確認）を止めた。値は読んでいない。Xcode の defaults とプロファイルの置き場所で Team ID が無いことを確かめた
