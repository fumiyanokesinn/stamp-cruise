# E-010-ios progress（ios PM）

- ブランチ: epic/E-010-ios（base origin/main 6687378。worktree e-010-ios）
- ハーネス版: b79310f（check-rev rc=10 → AGENTS.md・pm SKILL.md は手元と同じ、org.md を読み直して mark-rev）
- 検証の範囲: D-091 により領域ごと（static・db・core・app・e2e）。make verify 全体は回さない
- 着手前（6687378）: static PASS / core PASS / app PASS（33 件）。db・e2e は db ロックの中で測定中
- メンバーは Claude（sonnet-5-5・medium）。D-051 の解除が decisions に無いため

## 横断判断
- D-306 (ios PM) を commit（loop 372ac60、2026-12-02 14:16:56）
- Keychain の実測（使い捨てのアプリと使い捨てのシミュレーター。どちらも削除済み）: 署名なし -34018、仮署名ありで保存と再読み出しができた

## タスク
- wave 1 起動（2026-12-02 14:17:31 以降。D-306 のコミットより後）
  - E-010-ios-1 StampCore（task_8d2428a69717 / ctx_3782a2f89086）
  - E-010-ios-2 ビルド設定・時計（task_24c9849ebf15 / ctx_21fd7fa11cc1）
  - E-010-ios-3 ios/tools（task_da2cadadcea4 / ctx_36c3d9205d46）
- wave 2（wave 1 の取り込み後）: E-010-ios-4 App の接続と画面、E-010-ios-5 UI テスト

## PMO の判断
- D-096（msg_c95a94da0d6b）: 3 問とも推奨どおり。D-307 (ios PM) に反映した
- QA 作の受入テスト 2 本は、文言の置き換えだけを独立したコミットにする（QA が差分を確かめる）
- E-010-ios-3 に案内の文を伝えた

## ハーネスの記録
- PMO への質問の送信を bash-guard が 1 回止めた。質問文に保護されたフォルダの名前を書いていたため（実行はしていない）。名前を外して送り直した

## E-010-ios-3 の受入テスト（PMO の判断 msg_d177a2c0fe39）
- E-005_acceptance_test.ts は、写しに偽の ios/accounts.local.json を置く処理だけを足してよい。書式は D-306 (a)。期待値と確認は変えない。独立したコミットにし、QA が差分を確かめる
- 取り込みのときに確かめる: ファイルなしで終了コード 2 のテスト、git check-ignore ios/accounts.local.json
- 先に Orca から「答えなしで終わったので自分で決める」の知らせ（msg_34e059473af6）が来たが、同時に届いた PMO の判断に従った

## wave 1 の取り込み
- E-010-ios-1: worker_done 36d24b2 → check-ownership ok → merge 94d80f2。PM 実行 make verify-core PASS、make verify-static PASS
- E-010-ios-3: worker_done d9d11ae（受入テストの独立したコミット。追加だけ）と c10f767 → check-ownership ok → merge。PM の検証結果は次の記録に書く
- E-010-ios-2: 作業中
- 着手前の db PASS。着手前の e2e は実行中
- E-010-ios-3: merge cafa369。PM 実行 ios/tools/test.sh 142 件 PASS、make verify-static PASS
- 着手前の e2e PASS（スクリーンショット 11 枚）。着手前から落ちている領域は無い
- E-010-ios-5（UI テスト）を wave 1 の途中で起動（task/E-010-ios-5。base は cafa369。ファイルは E-010-ios-2 と重ならない。実行は統合後に PM が行う）
- E-010-ios-5: worker_done c41aadd（QA のテストの置き換えだけ）と decd5d7 → check-ownership ok → merge。UI テストは未実行（画面が無いため）。追加の依頼: 「もう一度選べる」を実際に押して確かめる
- QA に見てもらう差分: c41aadd は 2 本のテストのほか、testUnreachableServerShowsGentleOfflineAndRetry の「出ていない」の確認 1 行も新しい部品名に置き換えた（古い名前のままだと、必ず通る確認になるため）。D-096 の「2 本」に入らない 1 行なので、報告に書く
- E-010-ios-5 の追加: worker_done 7f2ac5a → check-ownership ok → merge。UI テストは未実行（画面が無いため）
- E-010-ios-2: 作業中（端末の表示で動作を確認）
- E-010-ios-2: worker_done e4fffdb → check-ownership ok → merge 5a59a25。PM 実行 make verify-static PASS、make verify-app PASS（41 件）。git check-ignore ios/accounts.local.json 成功。メンバーの報告: Keychain のテストは設定前 -34018・設定後 PASS、ファイルなしの Release ビルドは失敗、日付の受入テストは 18.7 秒で PASS（PM は未実行）

## wave 2
- E-010-ios-4（画面とサインイン）を起動。base 5a59a25。見本は完成図の project/Main.dc.html。ロゴ（E-015）と設定への案内文（E-016、D-123 に無い）は作らない
- E-010-ios-4: worker_done f99a278 → check-ownership ok → merge 496daa0（origin/main は 6687378 のまま）。メンバーの報告: core・app 77 件・static PASS、OwnerUITests 9 件 PASS、Release の実行ファイルに STAMPCRUISE_ と owner.current は 0 件、ファイルなしの Release は失敗
- PM の検査を開始（496daa0）: static・core・app → db ロックの中で db → e2e → e2e

## レビューと検査（496daa0）
- static PASS / core PASS / app PASS（77 件）/ db PASS / e2e 1 回目 PASS（16 枚）。2 回目は実行中
- orca-review 20261202-145741 round 1: 5 観点とも approve、must 0、imo 13
- 直す 9 件（E-010-ios-4 に follow-up）: logic-1.2、sc-ios-1.1、consistency-1.1〜1.4・1.6〜1.8
- 見送り 4 件: logic-1.1（開いたままセッションが切れたとき。開き直せば直る）、logic-1.3（ファイルの中身の検査。H-063 側）、sc-spec-1.1（spec.md・architecture.md の古い記述。ios PM の範囲外）、consistency-1.5（テストの重複）→ PMO に引き継ぎ先を決めてもらう
- visual-qa（496daa0 の e2e 1 回目の写真 6 枚）: owner-choice・owner-home・owner-error・owner-offline は合格（must なし）、owner-missing は must 1（見出しにアイコンが無い）→ E-010-ios-4 に追加で依頼。home-offline は比較用
  - 軽い点（今回は直さない）: 失敗の文言が出るとカードが上へずれる、文言が説明と見分けにくい、owner-home の「早めに寝る」の余白、星が日付に重なる（E-014）
  - 人が見て決める点: 文字の丸み、パネルの色の明るさとガラスらしさ、カードの塗りの濃さ

## 修正の取り込みと再確認
- 496daa0 の e2e 2 回目も PASS（16 枚）
- E-010-ios-4 の follow-up: worker_done 2aebb3b（レビューの 9 件とアイコン）→ check-ownership ok → merge c1b1c00。origin/main に新しい変更なし
- メンバーの報告: OwnerUITests は初回に 1 件落ち、1 回やり直して 9 件 PASS。落ちたテストの名前と原因は未確認。PM が e2e を 2 回動かして確かめる
- 採否を記録: fixed 9、deferred 4。recheck（round 2）を開始
- PM の検査（c1b1c00）を開始: static・core・app・ios/tools → db ロックの中で db → e2e → e2e。e2e の前後で seed の家族を比べる
- 決まりと違うこと（ios PM のミス）: recheck で --agent claude を付け忘れ、round 2 のレビュー役 5 人が Codex で起動した（D-051 は未解除）。PMO に質問中。答えが来るまで round 2 の結果を判定に使わない
- PMO の判断（msg_8d172952bdbb）: round 2 は Codex のままでよい。ただし 15 分の期限つき。1 人でもクレジット切れか 15 分で動かなければ、その役を止めて Claude で出し直す。途中の切り替えができなければ ask。次からは Claude を指定。完了報告に、どの役が Codex だったかを書く
- orca-review 20261202-145741: round 1 は 5 観点とも Claude、round 2（recheck）は 5 観点とも Codex。round 2 は must 0・imo 0、13 件の対応を全部承認。GATE: OK（c1b1c00。修正 9・見送り 4）
- PM の検査（c1b1c00、artifacts/final-2.log）: static PASS / core PASS / app PASS（83 件）/ ios/tools 142 件 / db PASS / e2e PASS 2 回（16 枚ずつ。2 回目は 28 件とも合格）。e2e の前後で seed の家族のメンバー・ルーティン・担当は同じ（14 行）
- Release: ファイルなしは exit 65「ios/accounts.local.json がありません。…」。ダミーのファイルでは成功し、accounts.json が入り署名も正しい。ダミーは削除済み
- DEBUG 専用の名前: strings では owner.current を判定できない（短い文字列は命令に埋め込まれる。対照の owner.choice も 0 件だった。メンバーの報告の「owner.current 0 件」も同じ理由で証拠にならない）。バイト列で数え直した: Release は owner.current 0・STAMPCRUISE_ 0・currentUserID 0（対照 owner.choice 1）、Debug は 2・18・10
- origin/main に新しい変更なし（6687378）
- ios PM の漏れ: 裏の作業の完了通知で起きた 2 回は check-rev を回していなかった（D-502 の mail の後は回す）
- 待ち: 落ちた 1 件の事実（E-010-ios-4 に質問）、owner-missing の visual-qa 再確認
- push: origin/epic/E-010-ios = c1b1c0051732c820c133cd1526589beef67e51e2（origin/main 6687378 から遅れ 0）
- visual-qa 再確認（artifacts/named2、c1b1c00 の e2e 2 回目の写真 5 枚）: 5 枚とも合格、must 0
- メンバー 4 の OwnerUITests 初回の失敗: testChosenLaunchWithUnreachableServerShowsHomeOffline「ホームの行が出ない」（不通にする前、サインイン直後の一覧待ち 15 秒）。実行は 15:13〜15:17、sim ロックだけ。E-011-be-qa が 15:13:50 以降に supabase db reset を含む変異テストを動かしており、時間は重なる。失敗の xcresult は上書きで消え、原因は断定できない
- ハーネスの穴: e2e.sh は sim ロックだけを取り、db ロックを取らない。別の worktree の db reset と同時に動きうる（PM は db ロックの中で e2e を動かした）
- 残り: worker_done

# 完了報告（ios PM）
- ブランチ: epic/E-010-ios。push した HEAD: c1b1c0051732c820c133cd1526589beef67e51e2（origin/main 6687378 を含む）

## 検証（c1b1c00。artifacts/final-2.log）
- RESULT static PASS / RESULT core PASS / RESULT app PASS（total=83 passed=83 failed=0 skipped=0）/ ios/tools/test.sh 142 passed 0 failed / RESULT db PASS / RESULT e2e PASS 16 screenshots（2 回。2 回目は 28 件中 28 件合格）
- e2e の前後で seed の家族のメンバー・ルーティン・担当は同じ（14 行を比較）
- 動かしていない: functions、assets、make verify の全体。全体は CI で確認（CI に app と e2e は無い）
- 条件 9: gitleaks を含む static PASS、レビュー、ファイルなしの Release ビルドは exit 65 で「ios/accounts.local.json がありません。アカウントのファイルを用意してからもう一度」。補助の証拠: バイト列の数は Release で STAMPCRUISE_ 0・owner.current 0、Debug で 18・2。上の currentUserID の数は対照が無いので証拠に使わない。ダミーのファイルは削除済み
- 条件 10: ios/tools のテストで確認。実機への配布は動かしていない（D-096 (3)）

## orca-review（20261202-145741）
- GATE: OK。指摘 13（must 0・imo 13）/ 修正 9 / 見送り 4 / 却下 0 / 重複 0 / レビュー役承認 13。2 巡
- round 1 は 5 役とも Claude。round 2 は 5 役（logic・sc-spec・sc-ios・sc-principles・consistency）とも Codex（PM の指定忘れ。PMO の条件つき承認の内）
- 見送り（PMO に追う先を決めてほしい）: logic-1.1 開いたままセッションが切れたときの回復（未決の振る舞い）/ logic-1.3 ファイルの中身の検査（H-063 で）/ sc-spec-1.1 docs/spec.md・docs/architecture.md の古い記述 / consistency-1.5 UI テスト補助の重複（E-012-ios で）

## 画面
- 写真: /Users/user/orca/workspaces/stamp-cruise/e-010-ios/artifacts/named2/（owner-choice・owner-home・owner-error・owner-missing・owner-offline の png）
- visual-qa 1 回目（496daa0）: owner-missing に must 1（アイコンなし）→ 修正。2 回目（c1b1c00）: 5 枚とも合格、must 0。ただし 2 回目の依頼文で PM が「丸みのある太めのゴシック」とスライドの条件を落とした
- PMO に決めてほしい点: 1 回目の visual-qa は、かな・漢字が標準のゴシックに見え、厳密に読むと全画面の must になり得るとした。直していない
- 今回入れていない: ロゴ（E-015）、設定への案内文（E-016）

## 人の確認（未確認）
- 条件 12（E-050 の後の実機 2 台）、実機の Liquid Glass、VoiceOver の実際の読み上げ、見た目の好み（パネルの明るさ・カードの濃さ・文字の丸み）

## QA・PMO に見てほしい差分
- c41aadd: D-096 の 2 本の置き換えに加え、testUnreachableServerShowsGentleOfflineAndRetry の 1 行（「出ない」の確認の identifier）も変えた。D-096 の「2 本」を超える
- d9d11ae: E-005 の受入テストの偽ファイル（PMO 承認済み）。E002DayChangeTests は D-095 で変えた
- メンバー 4 の報告: assertSignInPending の名前が古い。5xx の refresh で supabase-swift が保存済みセッションを消すかは未確認
- メンバー 4 の OwnerUITests は初回に 1 件失敗（testChosenLaunchWithUnreachableServerShowsHomeOffline「ホームの行が出ない」）、やり直しで 9/9。失敗の記録は上書きで消えた。原因不明（E-011-be-qa の db reset と時間が重なる）。PM の e2e 4 回（496daa0 で 2、c1b1c00 で 2）では落ちていない

## ハーネスが書いてあるとおりに動かなかった点
- 起動後の最初の ask が bash-guard に止められた。質問文に PMO 専用の場所の名前があったため（その場所の実行はしていない）。PM は名前を消して送り直した。D-502 の前だが、今の決まりなら聞くべき場面
- 「Your coordinator stopped without answering… Decide it yourself」が PMO の本当の答えと同時に届いた。PMO の答えに従った
- orca-review recheck は round 1 の agent を引き継がず auto で Codex になる
- PM の漏れ: 裏の作業の完了通知で起きたときに check-rev を回さなかったことがある
- e2e.sh は sim ロックだけで db ロックを取らない
- scripts/audit/__pycache__/ が未追跡で残る（触っていない）

# QA 前の直し（D-503。task_48a1fbdff1b6）
- origin/main d5f1dcb（E-011-be）を取り込んだ。ios/ に変更なし。seed の変更は「へんしゅう家族」の追加だけで、既存のテスト家族は変わらない。get_today は新しい関数で、iOS はまだ呼ばない（D-205・D-206 は影響しない見込み。検証で確かめる）
- 文字の実測（iOS 27.2）: system rounded が丸くするのは英字・数字だけ。日本語は HiraKakuInterface。標準の日本語の丸ゴシックは HiraMaruProN-W4 の 1 つで、太字が無く、.bold() も効かない。見本 artifacts/fontprobe/candidates.png
- PMO に質問中: 丸い・太めのどちらを優先するか（推奨 A: 丸ゴシックに同じ色の影を重ねて太く見せる）
- PMO の答えの代わりに Orca の「Decide it yourself」の通知（msg_64652e90e048）。推奨 A に決め、D-308 に記録。PMO の答えが後から来たら従う
- E-010-ios-4 に follow-up（文字の直し。Claude）
- PMO の答え（msg_ff409dc35ba8、D-504）: M PLUS Rounded 1c の Bold・ExtraBold をアプリに入れる。D-308 は取り消し、D-309 に置き換えた
- 取得: git clone（--depth 1 --filter=blob:none --sparse）で github.com/google/fonts 38f49ac の ofl/mplusrounded1c だけ。ガードに止められていない。OFL.txt がフォルダに無いので PMO に質問中
- PMO の答え（msg_1bbd801b607a、D-505）: 案 A。OFL 1.1 の本文は ofl/mplus1p/OFL.txt（38f49ac、sha256 da15da6b1496d4de18f97e2ad1b722ef8a1c121149c2c93b2cf7eac6ac27b35c）から。著作権の行は Bold・ExtraBold の両方で「Copyright 2016 The Rounded M+ Project Authors.」と確かめた。Reserved Font Name の記載は両方とも無い。メンバー 4 に伝えた
- また「Decide it yourself」の通知（msg_328c33837f2e）が PMO の答えと同時に届いた。PMO の答えに従った
- main を取り込んだ a3a22c3 の検査: static・core・app（83 件）・db PASS。e2e は実行中
- main を取り込んだ a3a22c3 の検査（文字の直しの前）: static・core・app（83 件）・db（3107 件）・e2e（28 件、16 枚）とも PASS。seed と D-205・D-206 の影響なし
- メンバー 4 が許可画面で停止（コマンドの末尾に git stash list）。D-093 (1) により deny した（apr_3ba7f589b2d6c57f）
- E-010-ios-4 follow-up（文字）: worker_done 6288d10 → check-ownership ok → merge 75ed2f7。PM が確かめたこと: Bold・ExtraBold の sha256 が D-309 と一致、OFL.txt の差は 1 行目だけ、アプリの変更は Theme・画面の書体指定・CenteredScroll・project.yml の除外だけ
- メンバーの報告: アプリの増え方は .ttf 約 7.2 MB（IPA 全体は未測定）。AccessibilityXXXL で見出しが語の途中で折り返る（切れてはいない）
- 検査 final-3（75ed2f7）: 実行中。recheck round 3（--agent claude、--diff a3a22c3..HEAD。main の取り込み分は除いた）: 開始。visual-qa: 開始（文字の条件とスライドつき）
- visual-qa（75ed2f7 と同じ中身の写真 19 枚。文字の条件とスライドつき）: 書体は合格（日本語・英字・数字とも丸く、混ざりなし）。ふつうの大きさの折り返し・はみ出しなし
  - 要修正: owner-choice-bottom-large が下へ動いていない。LargeTextUITests の isHittable は一部しか見えていなくても true になるので、「スクロールで届く」の証拠にならない（PM も見逃した）
  - must 1: home-offline に見出しとアイコンが無い。E-002 からある画面で書体の変更とは別。PMO に判断を頼む
  - 軽い点（未対応）: 最大の文字で語の途中の折り返し（「はどち/ら？」「スタン/プクル/ーズ」）、人型アイコンと丸が大きくならない、星が日付に重なる（E-014）
  - 画像が無い: 最大の文字での home の empty・offline・押印後
- 検査 final-3（75ed2f7）: static・core・app（89 件）・db PASS。e2e は実行中。recheck round 3: sc-principles は approve（指摘 0）、残り 4 役は待ち
- 検査 final-3（75ed2f7）: static・core・app（89 件）・db PASS、e2e 2 回 PASS（26 枚ずつ。2 回目 33 件）。seed の家族は前後で同じ（17 行）
- recheck round 3（5 役とも Claude）: 全員 approve、must 0、imo 10（重なりをまとめて 6 つ）。採否は修正後に記録する
  - 直す: logic-3.1・sc-spec-3.1・sc-ios-3.1（最大の文字で開かない画面）、logic-3.2・sc-spec-3.2（切れの判定なし）、logic-3.3・sc-spec-3.3（「もう一度」の太さ）、sc-ios-3.2（見出しの折り返し）、consistency-3.1（iconFont）、visual-qa の届くことの確認 → E-010-ios-4 に follow-up
  - 直さない: consistency-3.2（SHA256SUMS とフォントの一致を確かめるテスト。scripts/verify は ios PM の範囲外）
- PMO に質問中: 4 巡目のレビュー（決まりは 3 巡まで）、home-offline の見出しとアイコン（E-014 で扱う案）
- PMO の答え（msg_dbc7e6a07fd7、D-510）: 4 巡目は 1 回だけ、5 役とも Claude（起動前に確かめる）。must が出たら ask。最大の文字のテストは、直す前の画面で落ちることを確かめる（メンバー 4 に追加で頼んだ）。home-offline の見出しは E-014。visual-qa が must とした事実は完了報告に書く
- ハーネスの版が f0585bc になった（H-057）。正本を読み直し、mark-rev 済み。pm の文書に変更なし。main を epic に取り込んだ
- E-010-ios-4: worker_done e65771f（check-ownership ok。まだ取り込んでいない）。できなかったこと: home.stampNotice を最大の文字で開く（テスト用の家族のデータを変えずに出せない）
- e65771f の差し戻し: (1) D-510 の「直す前の画面で落ちる」が未確認（試した 3 画面は 1 画面に収まる）→ 選択の画面とホームの一覧でスクロールを止めて確かめる (2) testHome の確認が 4 件から 1 件に減った → 戻す
- E-010-ios-4: worker_done 812c69c → check-ownership ok → merge 5c8312a（origin/main から遅れ 0）
- D-510 の確認（メンバーの報告）: 長い画面でスクロールを止めると、新しいテストは 8 本中 4 本が落ちた（testHome・testOwnerChoice・testOwnerError・testOwnerOffline）。残り 4 本は 1 画面に収まるので落ちない。古いテスト（75ed2f7）は 5 本中 3 本が落ち、testOwnerChoiceReachableAtLargestText と testMissingConfigurationReachableAtLargestText は通った
- round 3 の採否: fixed 9、rejected 1（consistency-3.2）
- recheck round 4（5 役とも Claude、--diff 87cfc42..HEAD。main の H-057 は除いた）と、検査 final-4（5c8312a）を開始
- recheck round 4（5 役とも Claude、5c8312a）: 全員 approve、must 0、imo 3（logic-4.1・consistency-4.1・consistency-4.2。全部 LargeTextUITests）。round 3 の 10 件の対応は全部承認。3 件は deferred（追う先の案: E-012-ios）
- 検査 final-4（5c8312a）: static・core・app（89 件）・db PASS。e2e は実行中
- GATE: NG（見送り 3 件の承認に 5 巡目がいる）。D-510 の許可は 4 巡目の 1 回だけなので、PMO に質問中
- PMO の答え（msg_dc74b140b208、D-524）: 案 B。5 巡目はしない。GATE: NG のまま push し、軽い 3 件の見送りと理由、NG の事実を完了報告に書く。--by-user は使わない。UI テスト 2 回と写真の確認 → origin/main（f0585bc 以降）を取り込み → 変更領域の検証 → push → worker_done
- ハーネス更新の mail（msg_d3589b75b080）: f0585bc は読み直し・mark-rev 済み。動いているメンバーはいないので転送なし。「自分で決めて」の自動連絡には従わない（以前 1 回従って D-308 を決め、後で取り消した）
- e2e 1 回目（5c8312a）PASS（32 枚）。写真は artifacts/named3。visual-qa を開始
- visual-qa（5c8312a の e2e 1 回目、artifacts/named3 の 25 枚。文字の条件とスライドつき）: 合格 20 枚。must は 1 件（5 枚が該当: home-offline、home-offline-large、home-offline-bottom-large、home-rejected-large、home-rejected-bottom-large）= ホームの「つながらない」「合わない」パネルにアイコンと見出しが無い。D-510 (2) で E-014 に回した
  - 書体は丸ゴシックで混ざりなし。-bottom-large は最後の部品の全体が見える
  - 軽い点（直していない）: 最大の文字で語の途中の折り返し、人型アイコンと丸が大きくならない、押した後の文言が画面の下端に隠れやすい（アプリの動きかテストのスクロールかは不明）、パネル下端がホームインジケータに近い、スクロール中の文字がステータスバーに重なる、星と金の明暗差、空の円
  - 人の確認: パネルのガラスらしさ、漢字の字形、太さの好み、「スタンプクルーズ」の見出し、home-empty の文言の調子

# 完了報告 2（ios PM。task_48a1fbdff1b6、D-503〜D-524）
- push した HEAD: 5c8312a5f884c237ab820a5d8451db136bb6defa（epic/E-010-ios。origin/main f0585bc を含む）
- **GATE: NG のまま push した**（D-524）。NG の理由は、軽い指摘 3 件の見送りをレビュー役が承認していないことだけ。5 巡目はしていない。--by-user は使っていない

## やったこと
- 文字を M PLUS Rounded 1c の Bold・ExtraBold にした（D-504・D-505・D-309）。Theme の 1 か所で決め、Dynamic Type に追従する。OFL.txt・README・SHA256SUMS を置いた
- 文字を最大にしても切れないように、はみ出す画面をスクロールできるようにした。見出しのアイコンは、最大の文字のときだけ文字の上に置く
- origin/main の E-011-be と H-057 を取り込んだ。seed の変更は「へんしゅう家族」の追加だけで、既存のテスト家族は変わらない。iOS は get_today をまだ呼ばない。D-205・D-206 の影響は、検査では見つからなかった

## 検証（5c8312a。artifacts/final-4.log）
- RESULT static PASS / RESULT core PASS / RESULT app PASS（89 件）/ RESULT db PASS（3107 件）/ RESULT e2e PASS 32 screenshots を 2 回（db ロックの中。2 回目は 36 件中 36 件）
- e2e の前後で seed の家族は同じ（17 行）
- Release: ファイルなしは exit 65 で案内を出して失敗。ダミーのファイルでは成功し、.ttf 2 つと OFL.txt が入り、README.md と SHA256SUMS は入らない。DEBUG 専用の名前のバイト数: Release は STAMPCRUISE_ 0・owner.current 0、Debug は 18・2。ダミーは削除済み
- 動かしていない: functions、assets、ios/tools（この task で変えていない）、make verify の全体。全体は CI で確認（CI に app と e2e は無い）

## orca-review（20261202-145741）
- 4 巡。round 1・3・4 は 5 役とも Claude、round 2 は 5 役とも Codex
- 指摘 26（must 0）/ 修正 18 / 見送り 7 / 却下 1 / レビュー役承認 23
- 見送りのうち新しい 3 件（D-524、E-012-ios で直す）: logic-4.1 見出しなどの省略をテストが見つけられない（受入条件に触れるかは QA が判定）/ consistency-4.1 寸法の数値に名前と測った条件が無い / consistency-4.2 テストの名前
- round 3・4 に見せた差分は、文字の変更だけ（main の取り込み分は除いた）

## 見た目（visual-qa、artifacts/named3、25 枚）
- 書体は合格。**must 1 件（5 枚）: ホームの「つながらない」「合わない」パネルにアイコンと見出しが無い。** 直していない。D-510 (2) で E-014。QA の判定は QA がする
- 軽い点と人の確認は、上の visual-qa の行のとおり

## D-510 の条件「直したテストが、直す前の画面で落ちる」
- この形では確かめられていない。直す前の作りに戻した 3 画面は、最大の文字でも 1 画面に収まり、落ちなかった
- 代わりに、長い画面でスクロールを止めた: 新しいテストは 4 本が落ち、古いテストは「選択の画面」が通った。動かしたのはメンバー 4 で、PM は動かしていない

## 未確認・できなかったこと
- home.stampNotice を最大の文字で開くテスト（テスト用の家族のデータを変えずに出せない）
- 条件 12、実機の Liquid Glass、VoiceOver、見た目の好み、実機での起動時間（フォント 2 つで約 7.2 MB）、フォントを読み込めないときの system への切り替え

## ハーネスが書いてあるとおりに動かなかった点・PM のミス
- 「Decide it yourself」の自動連絡に 1 回従い、D-308 を決めてメンバーに頼んだ。PMO の答え（D-504）で取り消した（メンバーは編集前）
- 最初のレビューの案内で、最大の文字のテストの甘さを PM は見逃した。visual-qa が見つけた
- メンバー 4 が git stash list を含むコマンドで許可待ちになり、deny した（D-093）
- e2e.sh は db ロックを取らない（PM は db ロックの中で動かした）。フォントの取得は git clone で行い、止められていない

# 完了報告 3（ios PM。task_06917574f61d）
- ハーネス 51e48bc を読み直し、mark-rev 済み
- origin/main 51e48bc（E-032、H-200）を取り込んで push した。HEAD: 94e86f34e4756a892e2c541f7135fb4e2eb38574。ios/ の変更は無い（5c8312a と同じ）
- make check A="core app"（artifacts/check-94e86f3.log）: exit 0。RESULT core PASS build のみ / RESULT app PASS build のみ / CHECK: PASS（gitleaks core app）
- スクリーンショット: 撮り直していない。5c8312a のもの（32 枚）: /Users/user/orca/workspaces/stamp-cruise/e-010-ios/artifacts/named3/
- 指示どおり、テスト・QA・レビューはしていない。テストの結果は 5c8312a のもの（完了報告 2）で、94e86f3 では動かしていない
- 未確認: 94e86f3 のアプリの動き（組み立てだけ確認）、条件 12（実機 2 台）、実機の Liquid Glass、VoiceOver、見た目の好み、実機での起動時間、フォントを読み込めないときの切り替え、home.stampNotice の最大の文字
- 残り: visual-qa の must 1 件（ホームの「つながらない」「合わない」画面にアイコンと見出しが無い。E-014）、軽い 3 件（E-012-ios）。orca-review の GATE は NG のまま（D-524）
