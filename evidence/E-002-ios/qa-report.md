# E-002-ios 再 QA 報告（qa PM、2026-12-02）

- 判定: PASS（F-0308・F-0309 は make verify 全体を回していないので未確認）
- 対象: epic/E-002-ios f152d098656bc11115b0c9ea01b6a706fb32b0ec
- QA ブランチ: qa/E-002-ios-f152d098 HEAD 499c2a306c5359711153f1542bb66931de59fde0（受入テスト 44421fb + origin/main b79310f の取り込み）
- 取り込んだ main の変更は素材とハーネスだけ。ios/ と supabase/ は 44421fb と同じ

## 実行したもの
- 44421fb: db PASS（29 ファイル 829 件）、app PASS（33 件）、e2e PASS を続けて 2 回（各 19 件・11 枚）。db reset → e2e → e2e を 1 回の db ロックの中で実行
- 499c2a3: static PASS、core PASS（76 件）
- 全体は CI で確認（D-091）。CI に app・e2e の job は無いので、app・e2e の結果はここの記録だけ
- 衝突による再実行は無し

## 受入条件
- 1 一覧: testHomeListsSeedRoutinesInSortOrder、home-before.png、visual-qa
- 2 押印・3 再起動・4 代理押印: testStampOneSlotPersistsAcrossRelaunch（サーバーの stamps・残高も確認。1 回目はママ以外の丸）、home-after.png
- 5 日付: testDateHeadingIsServerFamilyToday。端末の時計を使うと落ちることは E002DayChangeTests と mutation-ui.txt で確認
- 6 空: testEmptyFamilyShowsEmptyMessage、home-empty.png
- 7 つながらない: testUnreachableServerShowsGentleOfflineAndRetry、home-offline.png
- 8 押印のロジック: E002AcceptanceStampCoreTests
- 9 サインイン: testWithoutCredentials…・testWithoutPassword…、gitleaks PASS、security レビュー指摘 0。Release ビルドに STAMPCRUISE_ の 4 つの名前・接続先・パスワードが無い（release-strings.txt）
- 10 繰り返し: verify-db の後の e2e 2 回とも PASS。丸を使い切ると、実装側と QA の押すテストが両方「未押印の丸がありません。make verify-db で seed に戻す」で FAIL（exhausted.txt）。make verify としては未確認
- 11 各領域 PASS、home-* の 4 枚あり。make verify の summary としては未確認
- 12 見た目の好み: 未確認（下の「人の確認」）
- D-087 (1) 線画: E-002-ios_icons.sql、visual-qa が 4 つとも線画と判定。前の figure.flexibility は落ちる（mutation-icon.txt）
- D-087 (2) 日付の変わり目: E002DayChangeTests 4 件（前面復帰・変わり目・タップ・サーバーが断った後）、E002AcceptanceDayChangeTests 8 件

## 検出力（わざと壊して落ちるか）
- StampCore 9 通り（mutation-core.txt）、HomeScreen 3 通り（mutation-ui.txt、失敗の理由も確認）、すべて検出

## visual-qa
must 0。imo: 星が日付の文字と重なる、カレンダーのアイコンの帯が塗り、つながらないときの文が細め

## orca-review（run 20261202-132915、1 巡、Claude、D-051）
logic・security・sc-spec・sc-principles・sc-negative すべて approve、must 0、imo 12（重複をまとめると 7 種類）。QA の手順により採否の記録と gate はしていない
1. 読み直しが重なると、古い応答が新しい一覧を上書きする（HomeStore.swift:91。次の見張りかタップで直る。logic-1.1）
2. 変わり目の後に読み直しが失敗しても、未押印の丸は前の日の日付で押印を送る（HomeStore.swift:114。サーバーの日付が変わっていれば断られる。logic-1.2）
3. 読み直しに成功しても「つながらないみたい」の案内が残る（HomeStore.swift:75。logic-1.3、sc-spec-1.1、sc-negative-1.3）
4. サインイン中に見張りが張り直されると止まる（HomeSession.swift:83、HomeScreen.swift:18。前面復帰とタップでは直る。logic-1.4、sc-negative-1.4）
5. 前面復帰・変わり目の画面の配線に実装側のテストが無い（logic-1.5、sc-spec-1.2、sc-negative-1.1）→ QA の受入テストで確認済み
6. 読み直しで押印済みと分かっても client_id を捨てない（HomeStore.swift:91。E-012 の取消で問題になる。sc-negative-1.2）
7. 見出しの UI テストは端末の時計の間違いを見つけられない（HomeUITests.swift:59。sc-negative-1.5）→ QA の受入テストで確認済み

## 人の確認が必要なもの
- 押印の色（D-085。E-012-ios で直す）
- パネルのガラスの見え方、ストレッチの左右矢印が伝わるか、行名の書体の丸み、「早めに寝る」の余白
- 実機での前面復帰・日付またぎ・圏外の動き、文字サイズを大きくしたときの表示
