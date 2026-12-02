# E-002-be QA 判定: PASS

- 対象 SHA: 6ad2b09d6e7b7eb3e9ae6e565d84f8d6c33381ad（epic/E-002-be。main 未取り込み。判定はこの SHA）
- QA ブランチ: qa/E-002-be-6ad2b09d @ 7639fd564a26bbdb0f36c9c3df080634b5bf67f7（受入テスト `supabase/tests/acceptance/E-002_*.sql` 6 ファイル）
- 実行日時: 2026-12-02 11:32 JST（make verify・サインイン・2 回目の verify-db）。共有スタックはハーネス正本の `scripts/verify/with-lock.py`（db・sim）で直列化して実行

## 受入条件と根拠

- 0 契約: D-200・D-201 (backend PM) は loop 208f1c7（2026-12-01 23:31:27）。最初のメンバー起動の progress は f6b4d6f（23:32:34）→ 起動より前。引数・戻り値 3 通り・エラー（22023 / 42501 / SC001 / SC002+detail / SC003）・7 テーブル・RLS・seed の識別子を含む
- 1 スキーマ: acceptance/E-002_schema.sql（has_table・has_column・col_is_unique・col_is_pk・既定値、user_id null 2 件可・別家族で同じ user_id は 23505）
- 2 family_today: acceptance/E-002_family_today.sql（03:59 / 03:59:59.999 / 04:00 JST、UTC 入力、day_start_hour 5 で 04:30→前日・05:00→当日、America/New_York）
- 3〜9・14 stamp: acceptance/E-002_stamp.sql（家族 A は Pacific/Pago_Pago・day_start_hour 23 で、家族の今日が UTC・東京・東京 4 時切替の日付のどれとも異なる固定にした。代理押印と created_by、台帳 ref_id、再送・duplicate・SC003・SC001（前日・翌日・UTC 日付・東京日付）・SC002 の detail 3 種・別家族ルーティン 42501・別家族ユーザー／家族なし／sub なし／anon 拒否、各エラー後に stamps・台帳・残高不変）
- 10・11 RLS: acceptance/E-002_rls.sql（7 テーブル × INSERT/UPDATE/DELETE を家族の大人で 21 文とも 42501。family_state の INSERT は upsert なので UPDATE 権限の剥奪でも 42501 になる点は弱いが、rls-attacker の ACL 確認で anon・authenticated は SELECT のみ、自家族の行数一致・他家族 0・家族なし 0・anon 0）
- 12・13・14 同時実行: acceptance/E-002_concurrency.sql（dblink 4 接続。第 3 接続が family_state を FOR UPDATE で持った門で A・B の両方が待ちになったことを assert してから開ける回と、門なしの回。別ルーティンは残高 = 押印数、同じ組は created 1・duplicate 1・同じ stamp・stamps 1 行・+1 だけ。コミット済みの全家族で sum = balance。最後に dblink で削除し残りが 0 を assert）。D-406 (qa PM) の例外
- 15 seed: acceptance/E-002_seed.sql（家族・メンバー順・ルーティン・担当 6 組・auth.users 3 人・identities）＋ auth-signin.txt（ローカル `/auth/v1/token?grant_type=password` が 3 人とも HTTP 200・access_token あり。トークンの値は記録しない）。migrations に seed の id・メール・パスワードは 0 件（grep）
- 16 make verify: verify.log / make-verify-stdout.log（static・db PASS、core・app・e2e PASS、functions・assets SKIP〔ディレクトリなし〕、FAIL 行なし）。verify-db-2nd.log で 2 回続けて PASS（db 15 ファイル 429 件）
- 17 人の確認: なし

## テストの検出力（ミュータント。各回 db reset 後に関数を置き換えて受入テストを実行、最後に reset で復元）

- family_state の FOR UPDATE を除去 → concurrency の AC13 が 5 件 FAIL
- family_date を東京 4 時固定に → family_today 2 件 FAIL、stamp は 3 件目（family_today の一致）で FAIL して以降が中断（60 件中 3 件で停止）
- 再送で +1 する → stamp 8 件 FAIL
- 家族チェックで家族を絞らない → stamp 5 件 FAIL（AC8・AC9）
- duplicate 判定を除去 → concurrency の AC13 が 5 件 FAIL、stamp は 23 件目の後の AC5 で一意制約違反により中断
- 日付チェックを除去 → stamp 9 件 FAIL（AC7 ほか）

## 残骸の確認

- 受入・実装役の concurrency を db reset なしで 2 回続けて実行 → 2 回とも PASS、前後で families 2・auth.users 3・stamps 0・ledger 0（増えない）

## rls-attacker（差分とスキーマのみ渡した）

- 他家族の読み書き・残高の不正加算・search_path・private 露出・anon 実行の経路なし
- nit: stamp の (4) が client_id を家族で絞らず (6) より前に SC003 を返すため、他家族の client_id の存在を判定できる（UUIDv4 で推測困難。D-200 の判定順どおり）

## orca-review（logic,security,sc-spec,sc-principles,sc-negative,sc-rls、1 巡、Claude）

- 6 観点とも approve、must 0、imo 4（修正なし）
  - security-1.1: seed.sql の固定パスワードが、リンク先への db reset で流れる経路が理屈の上ではある（通常の db push は seed を流さない）
  - sc-spec-1.1: QA の concurrency が D-201 (3) の例外の文言外 → D-406 (qa PM) で明記
  - sc-negative-1.1: 実装役の tests/database/E-002_seed.sql:101 が seed 家族の残高 0 を見ている（D-201 (1) の「行の存在だけ」とずれる。verify-db は毎回 reset 直後なので今は落ちない）
  - sc-negative-1.2: members.user_id → auth.users の FK が NO ACTION。アカウント削除を足すエピックで扱いの決定が要る
- security 観点の worker は初回 agent_not_in_foreground で起動失敗、1 回再起動して完了

## 注意

- main より古い SHA。main 取り込み後の再 QA の可能性あり（PMO の注意どおり）。ハーネス更新 f14247a・aa186fa の「origin/main 取り込み」は、判定対象を変えるため QA ブランチでは行っていない
