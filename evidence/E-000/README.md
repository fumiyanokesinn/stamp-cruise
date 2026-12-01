# E-000 QA 証跡（再 QA: 対象 SHA 79949fba / qa ブランチ qa/E-000-79949fba @ 1f65d1eb）

前回 QA（cb0e4c89 / qa/E-000-cb0e4c89 @ 0dbb2494）の証跡は git 履歴にある。下の一覧は再 QA で取り直したもの。

- db-start.log: make db-start → RESULT db-start PASS、exit 0（AC1）。共有スタックが起動済みの状態で実行
- verify-db-baseline.log: 対象 SHA そのまま（PM サンプル acceptance/E-000_sample.sql・database/E-000_sample.sql）で make verify-db → 両ファイル ok、RESULT db PASS、exit 0（AC2〜4）
- verify-db-qa.log: 前回 QA の受入テスト E-000_foundation.sql を取り込んだ HEAD 1f65d1eb。acceptance/E-000_foundation.sql .. ok、database/E-000_sample.sql .. ok、Tests=12、exit 0（AC3・AC4）
- verify-db-fail-okfalse.log: acceptance/ に select ok(false) の一時ファイル → RESULT db FAIL pgTAP 失敗、exit 2（AC5）。一時ファイルは削除し git status 空を確認
- verify-db-fail-planmismatch.log / -sqlerror.log / -nested.log / -brokenmigration.log: 前回 QA（cb0e4c89）の追加確認。db.sh・tests の仕組みは以後変わっていない
- auth-signup.txt: config.toml の [auth] enable_signup = true、[auth.email] enabled = true / enable_confirmations = false、起動中 Auth の GOTRUE_MAILER_AUTOCONFIRM=true。POST /auth/v1/signup → http 200、access_token あり、confirmation_sent_at なし（値は記録なし）（AC6）
- verify-functions.log: RESULT functions SKIP supabase/functions なし、exit 0（AC7）
- verify.log / make-verify-stdout.log: HEAD 1f65d1eb で make verify → static PASS・db PASS・functions SKIP・core PASS・app PASS（3/3）・e2e PASS（2 screenshots）・assets SKIP、VERIFY: PASS、exit 0（AC8）
- retry-79949fba/: 同じ HEAD での make verify 1・2 回目と診断の make e2e。app（1 回目のみ）・e2e が signal kill で FAIL。同時刻に e-030-asset・e-005-ios と PMO が同じシミュレーターで make e2e を回しており、PMO が止めた後の 3 回目で PASS
