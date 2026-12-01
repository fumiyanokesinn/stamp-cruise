# E-000 QA 証跡（対象 SHA cb0e4c89 / qa ブランチ qa/E-000-cb0e4c89 @ 0dbb2494）

- db-start.log: make db-start → RESULT db-start PASS、exit 0（AC1）。スタックは起動済み（他 worktree と共有）に対する実行。cold start は未確認
- verify-db-baseline.log: 対象 SHA そのまま（PM サンプル）で make verify-db → RESULT db PASS、exit 0（AC2〜4）
- verify-db-qa.log: QA 受入テスト E-000_foundation.sql 追加後（HEAD 0dbb2494）。acceptance/E-000_foundation.sql .. ok、database/E-000_sample.sql .. ok、Tests=12、exit 0（AC3・AC4）
- verify-db-fail-okfalse.log: acceptance/ に select ok(false) の一時ファイル → RESULT db FAIL、exit 2（AC5）
- verify-db-fail-planmismatch.log / verify-db-fail-sqlerror.log / verify-db-fail-nested.log: plan 不一致・SQL エラー・acceptance/ のサブディレクトリでも FAIL、exit 2（AC5 の追加確認）
- verify-db-fail-brokenmigration.log: 壊れた migration を一時的に置くと RESULT db FAIL「migrations 適用失敗」、exit 2
- 一時ファイルはすべて削除し、git status が空であることを確認済み
- auth-signup.txt: config.toml の [auth] enable_signup = true、[auth.email] enabled = true / enable_confirmations = false、起動中 Auth の GOTRUE_MAILER_AUTOCONFIRM=true。POST /auth/v1/signup が http 200、access_token あり、confirmation_sent_at なし（トークン値は記録していない）（AC6）
- verify-functions.log: RESULT functions SKIP supabase/functions なし、exit 0（AC7）
- verify.log: HEAD 0dbb2494 で make verify → static PASS・db PASS・functions SKIP、core/app/e2e/assets SKIP（範囲外）、FAIL なし、VERIFY: PASS（AC8）
