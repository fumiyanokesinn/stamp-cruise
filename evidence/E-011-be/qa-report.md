# E-011-be QA 報告（qa PM、2026-12-02）

- 判定: PASS（見送りの一覧の 6 は、PMO の決定 D-501 による見送り）
- 対象: epic/E-011-be の abf31d50e018a9613ef4b7b96ff6ff567a44ee31
- QA ブランチ: qa/E-011-be-abf31d50（HEAD 96c9768993cbcb641c8c30085ac5c345d529dad8）。足したのは受入テスト 11 本だけ
- main: 判定の直前に git fetch した。origin/main（6687378）に新しいコミットは無く、取り込むものは無かった

## 検証の結果
- make verify-db: 3 回とも PASS（53 ファイル 3107 本）。1 回目と 2 回目は続けて流した。3 回目は受入テストをコミットした後（verify-db-1st.log・verify-db-2nd.log・verify-db-final.log）
- make verify-static: PASS（verify-static.log）
- 元の SHA だけの状態: verify-db PASS（42 ファイル 2368 本）、verify-static PASS。QA のテストを足した後から流した（verify-db-baseline.log・verify-static-baseline.log）
- 全体（make verify）は流していない。全体は CI で確認（D-091）

## 受入条件
- 0 契約（F-0820）: 確認。D-204 のコミット 2eb3d35（13:35:38）は、実装の最初のコミット 9e21acc（13:52:27）より先。起動時刻そのものは git から分からない。D-204 のコミットの後、decisions.md から消えた行は 0（追記だけ）
- 1 作成（F-0801）: E-011_create.sql
- 2 入力の拒否（F-0821）: E-011_create.sql
- 3 規則の検査（F-0822）: E-011_rule.sql（作成と更新の両方）
- 4 更新（F-0823）: E-011_update.sql
- 5 並び替え（F-0804）: E-011_reorder.sql
- 6 アーカイブ（F-0805）: E-011_archive.sql
- 7 権限（F-0806）: E-011_rls.sql、http-check.txt
- 8〜10 予定の計算（F-0824・F-0825・F-0826）: E-011_today_schedule.sql、E-011_cases.sql
- 11 今日の予定の中身（F-0827）: E-011_today_rows.sql
- 12 例の表（F-0828）: E-011_cases.sql。表の全件が、実装とも QA の「ものさし」とも一致
- 13 移し替え（F-0829）: E-011_migration.sql、migration-replay.log（migration の実物を古い行に当てた）
- 14 同時の編集（F-0809）: E-011_concurrency.sql。verify-db を 2 回続けて PASS
- 15 直接書き込みの拒否と維持（F-0810）: E-011_rls.sql、E-011_migration.sql。E-002・E-010 の pgTAP も PASS。F-0300〜F-0309 は、seed の行が同じことだけを pgTAP で見た。画面テスト（make e2e）は流していないので、画面の動きは未確認。F-0308・F-0309 は元から passes: false
- 16 make verify の summary（F-0811）: 未確認。static と db だけ PASS を見た。features.json の F-0811 は passes: false のまま残した
- 17 人の確認: なし

## テストの見張りの力（mutation-check.txt）
わざと壊した関数 18 個を、受入テストがすべて見つけた。ロックを外した 2 個も含む。

## レビュー（orca-review run 20261202-144243、1 巡）
6 観点（logic・security・sc-spec・sc-principles・sc-negative・sc-rls）とも approve。must 0 件、imo 6 件。残った must は無い。
1 巡だけの決まりなので、採否の記録と gate は行っていない。

## 見送りの一覧（PMO に判断を頼むもの。受入条件には触れない）
1. 資料が古い（logic-1.1・sc-spec-1.1）: docs/architecture.md と docs/spec.md に、新しい列・RPC・繰り返しの決まりが入っていない
2. アーカイブ済みの行数に上限が無い（security-1.1、攻撃役の経路 3）: 作成とアーカイブを繰り返すと行が増え続ける。routines に family_id の索引が無いので、ほかの家族の読み取りも遅くなりうる
3. 名前の数え方（sc-negative-1.3）: 20 文字はコードポイントで数える。絵文字は 1 つで何文字にもなる。ゼロ幅スペースだけの名前は通る。E-011-ios と数え方をそろえる必要がある
4. 移し替えの UPDATE（sc-negative-1.1）: main に入るテストでは migration の文そのものを実行しない。QA は 1 回だけ実物で確かめた（migration-replay.log）
5. 本番に古い形の行があるか（sc-negative-1.2、D-145 の条件）: QA では未確認。出荷の前に PMO が確かめる
6. エネルギーを増やせる（攻撃役の経路 1）: **E-012-be で必ず直す（D-501）**。E-012-be が main に入るまで E-050（本番反映）へ進まない
   - 経路: 家族の大人が、同じ日に「create_routine → stamp → archive_routine」をくり返す。新しいやることなので二重押印にならず、50 件の上限はアーカイブ済みを数えない
   - 再現手順: DB を作り直した後に energy-loop.sql を流す。3 回くり返すとエネルギーが 3 増え、残るやることは 0 件（energy-loop.log）
   - 影響: 自分の家族だけ
   - 注意: energy-loop.sql は今の動きが続くことを確かめる形。回帰テストにするときは、期待値を「増えない」に変える
7. 予定日でないやることを押せる（攻撃役の経路 2）: 再現した（同じファイル）。E-012-be で直すと決まっている（D-128・D-158）
8. client_id が他の家族で使用済みかが分かる（攻撃役の経路 4）: ランダムな UUID を当てる必要がある。E-010-be と同じ性質で、契約（D-204）どおり
9. 2 次元の担当者の配列を渡すと 22023 でなく 0A000 になる（攻撃役の実測）。何も書かれず、家族の情報も漏れない

## 攻撃役（rls-attacker）
他の家族のデータを読む・書く経路は見つからなかった。

## 人の確認
なし

## 手順どおりでなかったこと
- 元の状態の検証を、自分のテストを書き始めた後に流した（C-20。qa-decisions.md の 10）
- 最初の受入テストの総当たりが重すぎて、verify-db を 1 回途中で止めた。止めたテストのプロセスが残ったので、自分のもの（番号と作業フォルダで確認）だけを強制終了した
- レビュー役 logic の報告に、共有のローカル DB が 05:46〜05:47 UTC（14:46〜14:47 JST）に 2 回止まって自動で復旧した、とある。1 回はこのレビュー役のクエリ、もう 1 回は別のセッションのクエリと書かれている。ほかの作業者の接続が切れた可能性がある
- ロックなしの確認（17・18）では、壊した関数を共有 DB に一時的に保存した。DB のロックの中で行い、作り直して戻した
- エネルギーの再現テストの 1 回目は、DB を作り直さずに流して失敗した。順番待ちの間に別の作業者が DB を使っていたので、E-011 の関数が無い版だったと見ている（未確認）。DB を作り直した 2 回目は通った
- 最初は経路 1 を、実行せずに不合格にしないと決めていた。手順の 5（見つかった経路は再現テストを書く）に合わないので、再現してから PMO に聞く形に直した。その前に features.json を passes: true でコミットしている（9326f84）
