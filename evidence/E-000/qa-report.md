# E-000 再 QA 報告

判定: PASS
qa/E-000-79949fba HEAD: 1f65d1ebf74918ee6e768582a21acf4373d6542a（push 済み。前回 QA の受入テスト supabase/tests/acceptance/E-000_foundation.sql を cherry-pick。PM サンプル acceptance/E-000_sample.sql を置き換え）
対象 SHA: 79949fba192127bc3ed3908bc3e9493d5d661ecc（一致を確認）。origin/main との差分は supabase/ のみ

## make verify の出力末尾（HEAD 1f65d1eb、3 回目）
RESULT static PASS
RESULT db PASS
RESULT functions SKIP supabase/functions なし
RESULT core PASS
RESULT app PASS tests: result=Passed total=3 passed=3 failed=0 skipped=0 expected_failures=0
RESULT e2e PASS 2 screenshots
RESULT assets SKIP assets/export/*.usdz なし
VERIFY: PASS (SKIP は上の一覧を参照)
exit=0

## 受入条件ごと
1. supabase/config.toml・migrations/（.gitkeep のみ）・seed.sql・tests/ あり。make db-start → RESULT db-start PASS、exit 0（共有スタック起動済みに対する実行。cold start は未確認）
2. make verify-db → RESULT db PASS、exit 0
3. database/E-000_sample.sql .. ok
4. 対象 SHA で acceptance/E-000_sample.sql .. ok、取り込み後 acceptance/E-000_foundation.sql .. ok。db.sh 無変更
5. acceptance/E-000_tmp_fail.sql（select ok(false)）→ RESULT db FAIL pgTAP 失敗、exit 2。未コミット
6. config.toml 182 enable_signup = true、228 [auth.email] enabled = true、233 enable_confirmations = false。ローカル signup → http 200、access_token あり、confirmation_sent_at なし。curl は hook で止まらなかった（G-001 解消済み）
7. make verify-functions → RESULT functions SKIP、exit 0
8. 上記。1・2 回目は app（1 回目）・e2e が signal kill で FAIL（retry-79949fba/）。原因は複数 worktree のシミュレーター取り合い（PMO 確認）。PMO が他の実行を止めた後の 3 回目で FAIL 行なし

## レビュー・攻撃役
- orca-review run 20261201-230915、1 巡、観点 logic,security,sc-spec,sc-principles,sc-negative,sc-rls（全員 Claude、D-051）すべて approve、must 0、imo 4。QA 手順により decide / gate は未実行
- rls-attacker: 起動せず。差分にテーブル・RLS・RPC・Storage・関数が無く対象なし

## PMO に渡す imo
- logic-1.1: E-000_foundation.sql のコメント「migrations の履歴テーブル」に対し、判定は has_schema('supabase_migrations') だけ（schema_migrations テーブルや適用有無は見ていない）。判定は make verify-db の出力で行っており影響なし
- sc-spec-1.1: 前回 QA の verify.log は ios 無しの時点の証跡 → 本 QA で E-001 取り込み後の HEAD で取り直し済み（解消）
- sc-negative-1.1: CI の db ジョブが supabase/setup-cli@v1 の version: latest で CLI を固定していない。config.toml は CLI 3.4.0 の既定（pgdelta・deno_version 2・major_version 17）から作られており、CLI の新版で CI 側の挙動が変わりうる
- sc-negative-1.2: 確認メールオフはローカル config.toml でのみ担保。本番プロジェクトへの反映経路は E-050 の範囲（前回 QA の imo と同旨）

## 取り込んだ受入テストの妥当性（E-000_foundation.sql、前回 QA 0dbb2494 の成果物）
- 全文を読んだ。9 件: has_extension('extensions','pgtap')・pass()・auth スキーマ・auth.users・auth.uid()・ロール anon/authenticated/service_role・supabase_migrations スキーマ
- has_extension は同じトランザクションで create extension した直後、pass() は無条件なので常に通る。残り 7 件は Supabase イメージが用意するものの存在確認で、後続 migrations で崩れたら落ちる土台の不変条件として妥当
- コメントと判定のずれ（logic-1.1）は上記 imo のとおり
- 条件 3〜5 の判定はテストの中身ではなく make verify-db の出力（ok 行・一時 ok(false) で exit 2）で行った。このファイルの ok 行が acceptance/ から実行されている証拠としては十分

## 手順どおりにならなかった箇所
- make verify を 3 回実行（1 回目 FAIL、1 回だけ再実行して FAIL、診断で make e2e 1 回、ask → PMO 判断 (a) で 3 回目）。verify-db の他 worktree との衝突は無し
- orca-review のレビュー役は --agent claude だけで起動（D-051 の --model claude-sonnet-5-5 --effort medium は orca-review CLI が受け付けない。前回 QA と同じ）
- 着手前の make verify（全体）は省略し、verify-db / verify-functions で baseline を取った

## 人の確認
なし
