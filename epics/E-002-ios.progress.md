# E-002-ios progress（ios PM）

- ブランチ: epic/E-002-ios（base origin/main a8cea44。worktree e-002-ios）
- ハーネス版: 76acdae（check-rev rc=10 → 正本と差分なしを確認して mark-rev）
- 着手前 make verify（2026-12-01 23:5x、a8cea44）: static PASS / db PASS / functions SKIP / core PASS / app PASS（3 tests）/ e2e FAIL（1 回目 E001AcceptanceTests.testSampleScreenShowsCoreValueOnScreen「Test crashed with signal kill.」、再実行 1 回も StampCruiseUITests-Runner「Test crashed with signal term before establishing connection.」。同時刻に別 worktree の xcodebuild 2 本が同じシミュレーター 82FA18E0… を使用中＝H-035 の共有競合。記録のみ）/ assets SKIP
- Codex: session usedPercent 100、D-051 (PMO) 未解除 → メンバーは Claude（--agent claude --model claude-sonnet-5-5 --effort medium）
- 前提: E-002-be（seed・RPC）はまだ main に無い（epic/E-002-be 実装中）。e2e の合格確認は E-002-be が main に入ってから取り込んで行う
- gitleaks: ローカル Supabase の固定 publishable key・seed のパスワードの文字列は検出されない（scratch で確認）

## 横断判断
- D-302 (ios PM) を commit（StampCore API・HomeStore の状態遷移・文言・識別子・launch environment・in-memory セッション・Theme・UI テストの繰り返し）

## タスク計画
- wave 1（並列、ファイル重複なし）: E-002-ios-1 StampCore（ios/Packages/StampCore/**）、E-002-ios-2 App の Supabase 接続と DEBUG サインイン（ios/project.yml、ios/StampCruise/Backend/**、ios/StampCruiseTests/**）
- wave 2（wave 1 取り込み後）: E-002-ios-3 gateway adapter・ホームの View・Theme・StampCruiseApp（ios/StampCruise/ の Backend 以外）、E-002-ios-4 UI テスト（ios/StampCruiseUITests/**）
- wave 1 起動（Claude sonnet-5-5 medium、new-child）: E-002-ios-1 StampCore（task_26e80e7b0812 / ctx_4206785acfa1）、E-002-ios-2 App 接続（task_7a141f379bac / ctx_ccc775800b1b）
- E-002-ios-1: worker_done 2b51fe9 → check-ownership ok → merge。PM 実行 make verify-core PASS（XCTest 29 件）。HomeStore を目視（D-302 どおり。保留 client_id は日付が変わっても残る→翌日の再送は SC003 で server 扱い→次の tap で新しい id。許容）
- E-002-ios-2: worker_done c301db8（supabase-swift 2.55.8 exactVersion、ATS 不要、127.0.0.1:54321 サインイン確認済み）→ check-ownership ok → merge。PM 実行 make verify-app PASS（13 tests）。未解決: supabase-swift の推移依存の版は未固定（Package.resolved が生成物 xcodeproj の中で git 管理外）→ 報告に載せる
- E-002-be: epic/E-002-be 6ad2b09 で完了・push 済み、main は未反映（QA・出荷待ち）。wave 2 の開発中は epic/E-002-be の supabase を一時 workdir に出して共有 DB を用意（seed が無いときだけ）
- wave 2 起動（Claude sonnet-5-5 medium）: E-002-ios-3 ホーム画面（task_e8ad6b7998f2 / ctx_60397f186a01）、E-002-ios-4 UI テスト（task_81c967e4957b / ctx_2e8adce85c67。View 無しで並行のため build-for-testing まで。実行は PM が統合後）
- E-002-ios-4: 質問（publishable key が pre-commit の gitleaks generic-api-key に当たる）→ D-303（その 1 行だけ gitleaks:allow）で回答。worker_done 0a94b5b（build-for-testing・swiftlint・verify-static PASS、未実行）→ check-ownership ok → merge。テストを目視（D-302 の識別子・HomeText・seed リテラル、押す丸 2 つ、XCTFail 文言 D-110）。実行は E-002-ios-3 取り込み後
- E-002-ios-3: worker_done e8100dd → check-ownership ok → merge。PM 実行: make e2e PASS（7 tests: HomeUITests 5 + E001 受入 2、screenshots 5、共有 DB は epic/E-002-be の seed）、make verify-static PASS、make verify-app PASS（25 tests）。注: supabase-swift が実行時に「Initial session emitted…emitLocalSessionAsInitialSession」の警告を出す（xcresult の Issue Description）
- visual-qa（home-before/after/empty/offline）: after・empty・offline 合格、before は must 1「ストレッチのアイコンが線画でない」＝seed（D-200 (backend PM)）の routines.icon `figure.flexibility` が塗りのシルエットしかない SF Symbol。App は icon をそのまま描く（D-109）→ ios では直さず報告（seed のアイコン選定は backend/PdM）。imo: パネルのシアン tint が枠だけ、empty の文字コントラスト、offline のボタンがガラスの中でガラスが重なる・コントラスト弱め、日付カレンダーアイコンが塗り寄り
- orca-review run 20261202-003010 起動（Claude 5 観点: logic,sc-spec,sc-ios,sc-principles,consistency）
- orca-review r1: 5 観点 approve、must 0・imo 9。採否: 直す logic-1.1（日付の境目で SC001 が続く→ SC001 で load し直す。StampCore）、sc-ios-1.1〜1.4（ガラスの重なり 2 件・VoiceOver の通知・Dynamic Type）、consistency-1.2（単体テストの 127.0.0.1:9）。見送り sc-spec-1.1（seed のアイコン figure.flexibility が線画でない→PMO・E-002-be へ）、sc-ios-1.5（home.routineIcon は受入 1 の確認に要る。E-010 の a11y でラベル）、consistency-1.1（SignInError の区別は E-010 で使う）
- follow-up: E-002-ios-1（SC001 で読み直す）、E-002-ios-3（review の ios 指摘 + visual-qa imo: パネルのシアン tint・empty のコントラスト + supabase-swift の emitLocalSessionAsInitialSession）
- E-002-ios-1 follow-up: worker_done 936adfb（修正前 32 件中 5 failures → 修正後 0）→ check-ownership ok → merge。PM 実行 make verify-core PASS。logic-1.1 fixed
- E-002-ios-3 follow-up: worker_done 6264134 → check-ownership ok → merge 69f2ef6。PM 実行 make verify-app PASS（27）、make e2e PASS（7 tests、screenshots 5、共有 DB の seed は未押印 2 で開始）。sc-ios-1.1〜1.4・consistency-1.2 fixed
- orca-review r2: 5 観点 approve、must 0、新規 imo 2（logic-2.1 日付が変わった後の保留 client_id、logic-2.2 読み直し後に前日の押印成功が新しい日に入る）→ E-002-ios-1 に follow-up 2
- E-002-ios-1 follow-up 2: worker_done 75c2aca（修正なし 6 failures → 0、37 tests）→ ownership ok → merge。PM 実行 verify-core PASS、verify-app PASS（27）。logic-2.1・2.2 fixed → recheck r3
- orca-review r3: 5 観点 approve、must 0、新規 imo 2。sc-spec-3.1（D-302 の記述と HomeStore の日付の境目の実装の差）→ D-304 (ios PM) を記録して fixed、consistency-3.1（テストの日付の作り方の揃え）→ deferred（E-012）。gate NG（2 件の対応承認に r4 が要る）→ pm skill の上限 3 巡のため PMO に ask

## 2026-12-02 orca-review 4 巡目（PMO 判断）

- recheck 3 巡上限を超えるため ask → PMO 判断（msg_dd3fd0d1ee5b）: 4 巡目を sc-spec・consistency の 2 観点だけ許可。GATE: OK 後、E-002-be の main 取り込みを PMO の知らせで待つ
- round 4（sc-spec・consistency）: 両観点 approve、must 0・imo 0。gate: 指摘 13 / 修正 9 / 見送り 4 / レビュー役承認 13 → GATE: OK（HEAD d799919）
- 次: PMO から E-002-be の main 取り込みの知らせを待つ → merge origin/main → make verify → make e2e → push → worker_done
- ハーネス更新 4f04a1a（H-044・D-034、org.md）: 読み直し・mark-rev。動いているメンバーなし（転送先なし）。origin/main（4f04a1a）を merge → 72680fc（コンフリクトなし、ios/StampCruise*・Packages・project.yml の差分なし）。E-002-be はまだ main に無い
- ハーネス更新 d31cf88（H-030/H-035: verify の db・sim ロック）: AGENTS.md・org.md・pm SKILL.md は変更なし。mark-rev。origin/main を merge → 3fbe317（コンフリクトなし）、verify-static PASS。転送先メンバーなし
- 気づき: db ロックと sim ロックは別。make verify の db（reset）と e2e の間に他 worktree が別の migrations で db reset すると、e2e が他のスキーマで動く余地が残る（worker_done で報告）
- ハーネス更新 55124b1（H-001: verify-assets が 2D 検査、architecture.md を D-015/D-019/D-020 に追従）: E-002-ios のホーム実装に影響なし。mark-rev。origin/main を merge（コンフリクトなし）、verify-static PASS。転送先メンバーなし
- ハーネス更新 0e96443（H-025/H-048、pm SKILL.md は asset 節だけ）: mark-rev。origin/main を merge → 9b9bec3（コンフリクトなし、ios 製品コード・supabase の差分なし）、verify-static PASS。転送先メンバーなし
- PMO 連絡（D-074）: 完成図 03 ホームを仕上げの visual-qa の基準に加える。範囲は変えない（完成形は E-014）。基準ファイルを scratchpad/design-ref/project/Home.dc.html に保存済み
- ハーネス更新 f14247a（H-064 image-openai planet ほか）: AGENTS.md・org.md・pm SKILL.md 変更なし。mark-rev。origin/main を merge（コンフリクトなし）、verify-static PASS。転送先メンバーなし
- ハーネス更新 aa186fa（H-074: ハーネス PMO・評価役の処理順）: PM の手順に影響なし。mark-rev。origin/main を merge（コンフリクトなし）、verify-static PASS。転送先メンバーなし
- E-002-be が main に入った（242c06f、PR #18、PMO 連絡）。origin/main を merge → 8fe22d6（コンフリクトなし。migrations・seed は epic/E-002-be と同一）。仕上げの make verify を実行中
- ハーネス更新 649e132（H-056、PM の手順に変更なし）: mark-rev。8fe22d6 の make verify 実行中に届いたため、完了後に merge し、最終 SHA で make verify → make e2e をやり直す
- make verify @8fe22d6: VERIFY: PASS（static/db/core/app 27/e2e 5 screenshots PASS、functions・assets SKIP）。649e132 を merge → d6f40c3。最終 SHA で make verify → make e2e を background 実行中
- orca-review round 5（PMO 指示の main 取り込み後の recheck）: epic の差分 origin/main...HEAD は d799919 時点と同一（34 files）。増分のうち統合に関わるのは E-002-be（5f95bcc..8fe22d6、supabase のみ）→ logic・consistency・sc-spec で --diff 5f95bcc..8fe22d6。他の増分は harness・assets・ios/tools（ios 製品コード・supabase に差分なし）
- round 5: logic・sc-spec approve（0 件）、consistency approve（imo 1: consistency-5.1 architecture.md の不変条件・RPC 一覧が family_today と食い違う）→ deferred（E-002-be の migration とハーネス文書で ios PM の範囲外。PMO へ引き継ぎ）→ round 6 で consistency に承認を求めている
- make verify @d6f40c3: VERIFY: PASS（static/db/core/app 27/e2e 5 screenshots PASS、functions・assets SKIP）。直後の make e2e は background の親シェルが先に終了し（出力ファイル空）、e2e 本体（with-lock.py → xcodebuild）が残って実行中 → 完了待ち（ハーネスの挙動として報告）
- round 6: consistency が 5.1 の見送りを承認、新たに imo 2（6.1 角丸の直書き・6.2 testFamilyID 表記）→ deferred（E-012）。recheck が CLI 上限 5 巡 → PMO に ask（msg_42d3d84a34fc、推奨 A: --force で round 7 を 1 回）
- PMO 判断（msg_02093d930556）: B。round 7 は回さない。6.1・6.2 の見送りを PMO が承認。worker_done に「GATE: NG は 6.1・6.2 の承認待ちだけで PMO が見送りを承認」と明記して push
- make e2e @d6f40c3（verify 直後）: FAIL。testListAndStamp・testDateHeadingMatchesServerToday が auth/v1/token の NSURLError -1001 タイムアウト。同時刻（11:56〜11:58）に e-010-be・e-010-be-1〜3 が supabase db reset（db ロックは e2e が持たない sim ロックと別 → H-030/H-035 の穴）。アプリの不具合ではない
- 再実行: with-lock.py db で db ロックを持ったまま make verify-db → make e2e（他の reset を止めた状態で確認）
- visual-qa（d6f40c3 の verify スクリーンショット 4 枚、基準: spec 設計原則・01、design-mood、完成図 03 ホーム）: must 0。imo: 早めに寝るのチップ幅のずれ・行の高さ（完成図は 1 行に丸 3 つ）、オフライン時に日付見出しが消える。人の確認: パネルの色が完成図より明るい、Liquid Glass の重なり、フォント（完成図は丸ゴ）、通常押印の色（spec はシアンのホログラム、完成図はゴールドの星）→ E-014 で扱う
- db ロックを持って make verify-db（PASS、Tests=429）→ make e2e（PASS 5 screenshots）→ 続けて reset なしで make e2e（PASS 5 screenshots、AC10 の再実行）
- push: origin/epic/E-002-ios = d6f40c3。gate: 指摘 16 / 修正 9 / 見送り 7 / レビュー役承認 14、GATE: NG（6.1・6.2 の承認待ちだけ、PMO が見送りを承認）。worker_done 送信

## 2026-12-02 差し戻し 1 回目（QA qa/E-002-ios-d6f40c3f 90af9d8、D-087、task_4bcacc16b47e）

- (1) seed のストレッチのアイコンが塗り (2) 開いたまま日付をまたぐと前日に押印済みの丸を今日の分として押せない（HomeStore.swift:66）
- 横断判断 D-305 (ios PM) を記録（アイコン arrow.left.and.right、E-002_seed.sql:48 の期待値も合わせる、HomeStore.refresh・nextDayStart・now 注入、前面復帰と変わり目の見張り）
- メンバー（Claude。Codex は使用率 41%・ok だが、iOS はシミュレーターと SPM 取得が要り Codex sandbox はネットワークなし）
  - E-002-ios-5 seed アイコン（ctx_ef017c79b0e8）: supabase/seed.sql:53、tests/database/E-002_seed.sql:48、新規 E-002-ios_seed_icons.sql
  - E-002-ios-6 日付の変わり目（ctx_b4e0897658b8）: StampCore、App Home・SupabaseHomeGateway、StampCruiseTests
- E-002-ios-5 done（77cbc44）: 直す前 FAIL（Failed test 3: (ストレッチ,figure.flexibility)）→ 直した後 verify-db PASS（Files=16 Tests=432）。check-ownership ok → merge
- E-002-ios-6 done（ef28ba1）: 直す前 StampCore 54 件中 14 失敗（QA シナリオ testStampedSlotOfYesterdayCanBeStampedAfterDayChange: stampCalls [] ≠ [2026-12-02] など）→ 直した後 verify-core 55 PASS・verify-app 32 PASS。D-305 からの差: HomeSession.tap の早期 guard を外した（押印済みの丸を store に渡さないと変わり目後も押せない）、既存 HomeStore テストの now を固定、families 0 行は server(code: nil)。check-ownership ok → merge a7e192b
- db ロック下で make verify → make e2e を実行中
- make verify @a7e192b（db ロック下）: VERIFY: FAIL。static FAIL swiftlint（HomeSessionTests.swift:113・131 multiple_closures_with_trailing_closure、SupabaseHomeGateway.swift:50 function_body_length 53 行）。db PASS（432）・core PASS・app PASS 32・e2e PASS 5。続く make e2e PASS。→ E-002-ios-6 follow-up（ctx_39fc4aea08a8）。ハーネス更新 cfacb1a は mark-rev 済み、follow-up の取り込み時に origin/main を merge
- E-002-ios-6 follow-up（8175d77）: static・core・app PASS。check-ownership ok → merge 0ab7eda、origin/main（cfacb1a）を merge → 1da37ca。db ロック下で make verify → make e2e を実行中
- orca-review round 7（PMO 指示の差し戻し後の recheck、上限超えのため --force）: 5 観点、--diff d6f40c3..0ab7eda（差し戻しの修正分）
- round 7: 5 観点 approve、must 0、imo 6。logic-7.1（refresh と押印の並走で押せた丸が消える）・logic-7.2（HomeSession の guard を外したことのテスト）・consistency-7.1・7.2 は E-002-ios-6 follow-up 2（ctx_b24f7e24d800）で直す。sc-ios-7.1 は logic-7.1 と重複。sc-spec-7.1（画面の配線のテスト）は E-014 へ見送り
- make verify @1da37ca: static・db・core・app 32 PASS まで確認（e2e 実行中）。follow-up 2 の取り込み後にやり直す
- make verify @1da37ca（db ロック下）: VERIFY: PASS（static・db・core・app 32・e2e 5）、続く make e2e PASS
- E-002-ios-6 follow-up 2（2993a66）: round 7 の 4 件を修正（並走で押印が消える → 世代番号、HomeSession 経由のテスト、Seed.beforeDayStart、select の id）。static・core・app 33 PASS。check-ownership ok → merge 77338c3（origin/main は取り込み済み）
- orca-review round 8（--force、5 観点）と、db ロック下の make verify → make e2e を実行中
- make verify @77338c3（db ロック下）: VERIFY: PASS（static・db・core・app 33・e2e 5）、続く make e2e PASS。round 8: 5 観点 approve・0 件 → GATE: OK（22 件 / 修正 13 / 見送り 8 / 重複 1 / 承認 22）
- visual-qa（差し戻し後）: must 0、アイコン 4 つとも線画（arrow.left.and.right）。imo: 日付の左のカレンダーアイコンが塗りに近い（E-014）。人の確認: 左右矢印がストレッチと読めるか
- push: origin/epic/E-002-ios = 77338c3。worker_done 送信

## 2026-12-02 E-010-be の取り込み（task_db7fecf58338）

- origin/main（22980ae E-010-be）を merge → f152d09（コンフリクトなし）。変更は supabase の migration 2 本（members に client_id・(family_id, display_name) unique、setup_fixed_family・add_child・update_member）・config（enable_signup=false）・テスト。アプリが読む列・RLS は変わらず、seed の表示名は家族内で一意なので E-002-ios 側の修正なし。iOS 製品コードの変更なし → recheck 不要
- db ロック下で make verify（指示どおり開始）→ 途中で D-091（ローカルは変更領域だけ）を受信。static・db・core・app 33 PASS、e2e 実行中だったので共有シミュレーターを中途で止めず完走させる
- make verify @f152d09（db ロック下）: VERIFY: PASS（static・db・core・app 33・e2e 5、functions・assets SKIP）。push: origin/epic/E-002-ios = f152d09。worker_done 送信
