# E-000 QA 報告

判定: PASS
qa/E-000-cb0e4c89 HEAD: 0dbb2494e3b51204db67e535da9f7bc1efe1de86（push 済み。受入テスト supabase/tests/acceptance/E-000_foundation.sql を含む。PM のサンプル acceptance/E-000_sample.sql を置き換え）
対象 SHA: cb0e4c893ae65e762da0866d7404cbaec3181325（一致を確認）

## make verify の出力末尾（HEAD 0dbb2494、artifacts/verify.log → evidence/E-000/verify.log）
RESULT static PASS
RESULT db PASS
RESULT functions SKIP supabase/functions なし
RESULT core SKIP StampCore なし
RESULT app SKIP ios/project.yml なし
RESULT e2e SKIP ios/project.yml なし
RESULT assets SKIP assets/export/*.usdz なし
VERIFY: PASS (SKIP は上の一覧を参照)
exit=0
※ functions・core・app・e2e・assets は SKIP（PASS ではない）。受入条件 8 で許容された範囲

## 受入条件ごと
1. make db-start → RESULT db-start PASS、exit 0（db-start.log）。ただし起動済みの共有スタックに対する実行で、cold start（supabase start から）は未確認。db reset で db・auth 等のコンテナは再作成され、auth の env は config どおり
2. migrations 空（.gitkeep のみ）で make verify-db → RESULT db PASS、exit 0（verify-db-baseline.log）
3. supabase/tests/database/E-000_sample.sql .. ok（verify-db-baseline.log / verify-db-qa.log）
4. 対象 SHA では acceptance/E-000_sample.sql .. ok、QA 置き換え後は acceptance/E-000_foundation.sql .. ok（Tests=12 = 9 + 3）。db.sh は変更なし
5. acceptance/ に select ok(false) の一時ファイル → RESULT db FAIL、exit 2。plan 不一致・SQL エラー・サブディレクトリ・壊れた migration でも FAIL。一時ファイルはコミットしていない（git status 空を確認）
6. config.toml [auth] enable_signup = true、[auth.email] enabled = true、enable_confirmations = false。ローカル POST /auth/v1/signup（anon key）→ http 200、access_token あり、confirmation_sent_at なし（auth-signup.txt。トークン値は記録なし）。curl は hook で止まらなかった
7. supabase/functions なしで make verify-functions → RESULT functions SKIP、exit 0（verify-functions.log）
8. 上記 make verify のとおり

## レビュー・攻撃役
- orca-review run 20261201-225022、1 巡、観点 logic,security,sc-spec,sc-principles,sc-negative,sc-rls すべて approve、must 0、imo 6。QA 手順（1 巡・修正なし）により decide / gate は未実行
- rls-attacker: 起動せず。差分にテーブル・RLS・RPC・Storage が無く対象なし（sc-rls 観点は差分を見て approve）

## PMO に渡す imo
- sc-negative-1.2: 受入条件 6（確認メールなし signup）を自動で見るテストが無い。config.toml が後で変わっても make verify は検出しない。pgTAP からは Auth 設定が見えないので、足すには検証スクリプトの変更（PMO 管轄）が要る
- sc-rls-1.1: config.toml の auto_expose_new_tables が既定（true）で、public の新テーブルの RLS 有効化漏れを止める横断テストが無い。E-002-be で扱う事項
- sc-spec-1.1: docs/architecture.md の Auth が「Sign in with Apple」のまま。D-019/D-020 と食い違い
- logic-1.1 / sc-negative-1.1: QA 受入テスト 9 件のうち has_extension('extensions','pgtap')（同じトランザクションで create extension 直後）と pass() の 2 件は常に通る。残り 7 件も Supabase イメージが用意するものの存在確認。条件 3〜5 の判定は make verify-db の出力（失敗系の一時実行を含む）で行っており、判定は変わらない
- sc-spec-1.2: レビュー役は HEAD での verify-db 証跡が無いと指摘したが、verify-db-qa.log と verify.log が HEAD 0dbb2494 での実行

## 手順どおりにならなかった箇所
- 着手前の make verify（全体）は省略し、verify-db のみ baseline を取った。最終の make verify は 1 回だけ実行
- orca-review start が e-001-qa の run 20261201-225012 と同じ秒で FileExistsError。1 回再実行して 20261201-225022 で起動。e-001 側の run は 5 観点とも回収済みで壊れていないことを確認
- D-051 の --model claude-sonnet-5-5 --effort medium は orca-review CLI が受け付けず、--agent claude だけ指定
- verify-db の他 worktree との衝突による再実行は無し

## 人の確認
なし
