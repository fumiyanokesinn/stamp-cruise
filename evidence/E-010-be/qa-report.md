# E-010-be QA 報告（qa PM、2026-12-02）

- 判定: PASS
- 対象: epic/E-010-be 89c80cbb3b772b915c6490a7657c0dff354edcd7（差分 origin/main...89c80cbb）
- QA ブランチ: qa/E-010-be-89c80cbb HEAD 412cd7ba5b3d7b8020aadf0d58c87ded758f335c（受入テスト supabase/tests/acceptance/E-010_*.sql 6 本を追加）

## 受入条件と確認
- 0 契約（F-0620）: ac0-contract.txt（D-203 のコミット 11:53:08 < 最初のメンバーのコミット 11:56:47）
- 1 不要な経路（F-0621）: E-010_absent_paths.sql + ac1-migrations-diff.txt（2 本とも A）
- 2 setup_fixed_family（F-0622）: E-010_setup_fixed_family.sql（作成・既定値・順序・再実行・名前変更後の再実行・SC013/SC014/SC011/SC012/22023・何も書かない・anon/authenticated/JWT 偽装/role なしの拒否・作った家族で大人 2 人が押印）
- 3 サインアップ停止（F-0623）: ac3-signup.txt（signup 422 signup_disabled、test-papa / test-mama のサインイン 200）
- 4 子どもの追加（F-0610）: E-010_add_child.sql（stamp の担当者として押印・再送・SC003・別家族/未所属/anon の拒否・上限 8・名前とアイコンの不正・重複）
- 5 メンバーの変更（F-0611）: E-010_update_member.sql
- 6 同時の追加（F-0624）: E-010_concurrency.sql（門あり・門なし・同じ client_id の同時送信。D-408 (qa PM) の例外）。make verify の db と make verify-db を続けて 2 回 PASS（verify.log・verify-db-2nd.log）
- 7 読み取り（F-0625）・8 直接書き込み（F-0626）: E-010_rls.sql
- 9 E-002 の維持（F-0614）・10 make verify（F-0615）: verify.log（static・db・core・app・e2e PASS、functions・assets SKIP、FAIL なし。pgTAP 27 ファイル 824 件）
- 11 秘密情報（F-0627）: static（gitleaks）PASS、差分とテストに @example.com / @example.test 以外のメールアドレス無し、orca-review r1 must 0

## 受入テストの検出力
mutation-check.txt: 家族チェック除去（add_child・update_member）・上限 9・重複検査除去・service_role 判定除去・大人の順序反転の 6 種をトランザクション内で入れ、いずれも該当テストが FAIL。

## orca-review（run 20261202-125032、1 巡）
logic・security・sc-spec・sc-principles・sc-negative・sc-rls すべて approve、must 0、imo 1（sc-negative-1.1: 実装役テストにアイコンだけの変更が無い → QA 受入テストで確認、実装役テストの補強は backend PM へ申し送り。deferred）

## rls-attacker
他家族のデータを読む・書く経路は無し。観察（非ブロッキング）: members.client_id が全家族で一意のため、別家族の大人が既に使われた client_id かどうか（SC003 か created か）を知れる・先に使うと相手の add_child が SC003 になる。D-203 (b-1)(4) の契約どおりで、端末生成の UUID を知る必要がある。PostgREST 経由ではない authenticator ロールの set_config('role') は Supabase 基盤の性質で差分固有ではない。

## 人の確認
なし（2 台の iPhone での確認は E-010-ios 条件 10）。本番の家族・2 アカウントの作成は E-050 で未実施。

## 環境の衝突（共有スタック。各 1 回だけ再実行）
- ロック外で受入テスト 4 本を試走 → `function public.setup_fixed_family(...) does not exist`（他 worktree の db reset で main のスキーマだった）。db ロックの中で自分の reset の後に 6 本を流し直して PASS（208 件）
- mutation 確認の 1 回目 → `column m.client_id does not exist`（他 worktree の reset）。db ロックの中で reset してから流し直し、6 種とも検出
- サインアップの curl の 1 回目 → HTTP 503 `name resolution failed`（e-031-asset の db reset で auth 再作成中）。1 回だけ再実行して 422 `signup_disabled`
- 共有スタックは QA worktree（enable_signup = false）から db ロックの中で 2 回 stop/start したので、今はサインアップ無効の config で動いている
- QA ブランチは brief の SHA 89c80cbb + 受入テスト 1 コミット。ハーネス更新（main cfacb1a）は取り込んでいない（検証した SHA から離さないため）

## main 取り込み後（PMO の依頼。出荷候補の HEAD）
- qa/E-010-be-89c80cbb に origin/main（cfacb1a）を merge → HEAD e96809f160abef79b02c79762014614b19b02a2d（push 済み）。main 側の差分は .claude/skills・docs/org.md・scripts/audit・scripts/verify の 5 ファイルだけで、supabase/ は 412cd7b と同じ。上の「ハーネス更新は取り込んでいない」は 412cd7b の時点の記述
- make verify: static・db・core・app・e2e PASS、functions・assets SKIP、FAIL なし（pgTAP 27 ファイル 824 件 PASS。verify-after-main-merge.log）。続けて make verify-db も PASS（27 ファイル 824 件。verify-db-after-main-merge.log）
- orca-review・mutation・signup の確認は 412cd7b（製品コードは 89c80cbb）に対するもので、取り込み後にはやり直していない
