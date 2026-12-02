-- E-002-be 受入（QA）条件 3〜9・14: stamp RPC（F-0005・F-0006・F-0007・F-0202〜F-0209）
-- now() はトランザクション内で固定で、stamp の中の now() も同じ値になる（壁時計の境界に依存しない）。
-- 家族 A は Pacific/Pago_Pago（UTC-11）・day_start_hour 23 にする。家族の「今日」は、どの時刻に実行しても
-- UTC の日付・東京の日付・東京 4 時切り替えの日付のどれとも違う日になる（current_date や固定の timezone を使う実装は落ちる）
begin;
create extension if not exists pgtap with schema extensions;
select plan(60);

-- 補助（トランザクションと一緒に消える） -------------------------------------
create schema qa_e002_stamp;
grant usage on schema qa_e002_stamp to authenticated, anon;

-- 文を実行して 'ok' か 'SQLSTATE|message|detail' を返す（呼んだロールの権限で動く）
create function qa_e002_stamp.err(p_sql text) returns text language plpgsql as $$
declare v_state text; v_msg text; v_detail text;
begin
  execute p_sql;
  return 'ok';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text, v_detail = pg_exception_detail;
  return v_state || '|' || v_msg || '|' || coalesce(v_detail, '');
end;
$$;
grant execute on function qa_e002_stamp.err(text) to authenticated, anon;

-- 家族の書き込み状態のスナップショット（postgres で呼ぶ）
create function qa_e002_stamp.snap(p_family uuid) returns text language sql as $$
  select format('stamps=%s ledger=%s sum=%s balance=%s',
    (select count(*) from public.stamps where family_id = p_family),
    (select count(*) from public.energy_ledger where family_id = p_family),
    (select coalesce(sum(amount), 0) from public.energy_ledger where family_id = p_family),
    (select energy_balance from public.family_state where family_id = p_family));
$$;

-- 準備 -----------------------------------------------------------------------
insert into auth.users (id, email) values
  ('ac022100-0000-4000-8000-0000000000a1', 'qa-e002-stamp-a1@example.test'),
  ('ac022100-0000-4000-8000-0000000000a2', 'qa-e002-stamp-a2@example.test'),
  ('ac022100-0000-4000-8000-0000000000b1', 'qa-e002-stamp-b1@example.test'),
  ('ac022100-0000-4000-8000-0000000000ff', 'qa-e002-stamp-nofamily@example.test');

insert into public.families (id, name, timezone, day_start_hour) values
  ('ac022000-0000-4000-8000-00000000000a', 'qa stamp A', 'Pacific/Pago_Pago', 23),
  ('ac022000-0000-4000-8000-00000000000b', 'qa stamp B', 'Asia/Tokyo', 4);

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('ac022200-0000-4000-8000-0000000000a1', 'ac022000-0000-4000-8000-00000000000a',
   'ac022100-0000-4000-8000-0000000000a1', 'adult 1', 'preset1', 'adult'),
  ('ac022200-0000-4000-8000-0000000000a2', 'ac022000-0000-4000-8000-00000000000a',
   'ac022100-0000-4000-8000-0000000000a2', 'adult 2', 'preset2', 'adult'),
  ('ac022200-0000-4000-8000-0000000000ac', 'ac022000-0000-4000-8000-00000000000a',
   null, 'child', 'preset3', 'child'),
  ('ac022200-0000-4000-8000-0000000000b1', 'ac022000-0000-4000-8000-00000000000b',
   'ac022100-0000-4000-8000-0000000000b1', 'adult B', 'preset4', 'adult');

-- r01: 3 人とも担当 / r02: 大人 1 だけ / r03: アーカイブ済み（大人 1 担当）/ rb: 家族 B（大人 B 担当）
insert into public.routines (id, family_id, title, icon, sort_order, archived_at) values
  ('ac022300-0000-4000-8000-000000000001', 'ac022000-0000-4000-8000-00000000000a', 'all', 'drop', 1, null),
  ('ac022300-0000-4000-8000-000000000002', 'ac022000-0000-4000-8000-00000000000a', 'adult 1 only', 'book', 2, null),
  ('ac022300-0000-4000-8000-000000000003', 'ac022000-0000-4000-8000-00000000000a', 'archived', 'book', 3, now() - interval '1 day'),
  ('ac022300-0000-4000-8000-00000000000b', 'ac022000-0000-4000-8000-00000000000b', 'family B', 'drop', 1, null),
  -- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやること（A: r04 を 3 人、B: rc を大人 B が担当）を足す
  ('ac022300-0000-4000-8000-000000000004', 'ac022000-0000-4000-8000-00000000000a', 'unstamped A', 'drop', 4, null),
  ('ac022300-0000-4000-8000-00000000000c', 'ac022000-0000-4000-8000-00000000000b', 'unstamped B', 'drop', 2, null);

insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000a1'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000a2'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a1'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000003', 'ac022200-0000-4000-8000-0000000000a1'),
  ('ac022000-0000-4000-8000-00000000000b', 'ac022300-0000-4000-8000-00000000000b', 'ac022200-0000-4000-8000-0000000000b1'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000004', 'ac022200-0000-4000-8000-0000000000a1'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000004', 'ac022200-0000-4000-8000-0000000000a2'),
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000004', 'ac022200-0000-4000-8000-0000000000ac'),
  ('ac022000-0000-4000-8000-00000000000b', 'ac022300-0000-4000-8000-00000000000c', 'ac022200-0000-4000-8000-0000000000b1');

-- 家族 A の今日をテスト側の式で出す（family_today と一致することも確かめる）
select set_config('t.today', ((now() at time zone 'Pacific/Pago_Pago') - interval '23 hours')::date::text, true);

select ok(current_setting('t.today')::date not in (
    (now() at time zone 'UTC')::date,
    (now() at time zone 'Asia/Tokyo')::date,
    ((now() at time zone 'Asia/Tokyo') - interval '4 hours')::date),
  'setup: family A today differs from UTC / JST / JST-4h dates (discriminating fixture)');

select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), 'stamps=0 ledger=0 sum=0 balance=0',
  'setup: family A starts with nothing written and balance 0');

-- 大人 1 として呼ぶ
set local role authenticated;
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);

select is(public.family_today('ac022000-0000-4000-8000-00000000000a', now()), current_setting('t.today')::date,
  'setup: family_today(A, now()) matches the expected family date');

-- 条件 3: 押印（大人 1 が子どもの分） ------------------------------------------
select set_config('t.s1', public.stamp(
  'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000001')::text, true);

select is(current_setting('t.s1')::jsonb ->> 'outcome', 'created', 'AC3: first stamp returns outcome created');
select is((current_setting('t.s1')::jsonb ->> 'energy_added')::int, 1, 'AC3: first stamp adds 1 energy');
select is((current_setting('t.s1')::jsonb ->> 'energy_balance')::int, 1, 'AC3: returned balance is 1');

reset role;
select results_eq(
  $$select family_id, routine_id, member_id, date, client_id, created_by from public.stamps
    where family_id = 'ac022000-0000-4000-8000-00000000000a'$$,
  $$values ('ac022000-0000-4000-8000-00000000000a'::uuid, 'ac022300-0000-4000-8000-000000000001'::uuid,
            'ac022200-0000-4000-8000-0000000000ac'::uuid, current_setting('t.today')::date,
            'ac022400-0000-4000-8000-000000000001'::uuid, 'ac022200-0000-4000-8000-0000000000a1'::uuid)$$,
  'AC3: one stamps row for (routine, child, today) with created_by = caller member (adult 1)');
select is((select id::text from public.stamps where client_id = 'ac022400-0000-4000-8000-000000000001'),
  current_setting('t.s1')::jsonb -> 'stamp' ->> 'id', 'AC3: returned stamp.id is the stored row id');
select results_eq(
  $$select amount, reason, ref_id from public.energy_ledger where family_id = 'ac022000-0000-4000-8000-00000000000a'$$,
  $$select 1, 'stamp'::text, id from public.stamps where client_id = 'ac022400-0000-4000-8000-000000000001'$$,
  'AC3: energy_ledger has one row +1, reason stamp, ref_id = stamp id');
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), 'stamps=1 ledger=1 sum=1 balance=1',
  'AC3: family_state.energy_balance is +1');
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000b'), 'stamps=0 ledger=0 sum=0 balance=0',
  'AC3: the other family is untouched');

-- 大人 1 が大人 2 の分、自分の分
set local role authenticated;
select is(public.stamp('ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000a2',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000002') ->> 'outcome', 'created',
  'AC3: adult 1 can stamp for the other adult (D-030)');
select is((public.stamp('ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a1',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000003') ->> 'energy_balance')::int, 3,
  'AC3: adult 1 stamps own routine, balance 3');

-- 大人 2 が大人 1 の分（created_by は大人 2）
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000a2', 'role', 'authenticated')::text, true);
select is(public.stamp('ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000a1',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000004') ->> 'outcome', 'created',
  'AC3: adult 2 can stamp for adult 1');

reset role;
select is((select created_by from public.stamps where client_id = 'ac022400-0000-4000-8000-000000000004'),
  'ac022200-0000-4000-8000-0000000000a2'::uuid, 'AC3: created_by is the calling adult (adult 2)');
select is((select created_by from public.stamps where client_id = 'ac022400-0000-4000-8000-000000000002'),
  'ac022200-0000-4000-8000-0000000000a1'::uuid, 'AC3: created_by for the proxy stamp is adult 1, member is adult 2');
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), 'stamps=4 ledger=4 sum=4 balance=4',
  'AC3: four stamps -> four ledger rows and balance 4');
select set_config('t.snap', qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), true);

-- 条件 4: 同じ client_id・同じ引数の再送 ----------------------------------------
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select set_config('t.s1b', public.stamp(
  'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000001')::text, true);
select is(current_setting('t.s1b')::jsonb ->> 'outcome', 'replayed', 'AC4: resend returns outcome replayed');
select is(current_setting('t.s1b')::jsonb -> 'stamp', current_setting('t.s1')::jsonb -> 'stamp',
  'AC4: resend returns the same stamp as the first call');
select is((current_setting('t.s1b')::jsonb ->> 'energy_added')::int, 0, 'AC4: resend adds no energy');
select is((current_setting('t.s1b')::jsonb ->> 'energy_balance')::int, 4, 'AC4: resend reports the unchanged balance');
-- 3 回目も同じ
select is(public.stamp('ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000001') -> 'stamp' ->> 'id',
  current_setting('t.s1')::jsonb -> 'stamp' ->> 'id', 'AC4: a third send still returns the first stamp');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC4: resends change neither stamps, ledger nor balance');

-- 条件 5: 同じ組に別の client_id --------------------------------------------
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000a2', 'role', 'authenticated')::text, true);
set local role authenticated;
select set_config('t.s5', public.stamp(
  'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000005')::text, true);
select is(current_setting('t.s5')::jsonb ->> 'outcome', 'duplicate', 'AC5: same pair with another client_id succeeds as duplicate');
select is(current_setting('t.s5')::jsonb -> 'stamp' ->> 'id', current_setting('t.s1')::jsonb -> 'stamp' ->> 'id',
  'AC5: duplicate returns the existing stamp');
select is((current_setting('t.s5')::jsonb ->> 'energy_added')::int, 0, 'AC5: duplicate adds no energy');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC5: duplicate writes nothing (stamps, ledger, balance unchanged)');
select is((select count(*)::int from public.stamps where client_id = 'ac022400-0000-4000-8000-000000000005'), 0,
  'AC5: the second client_id is not stored');

-- 条件 6: client_id の使い回し（別の組） --------------------------------------
set local role authenticated;
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a1',
    current_setting('t.today'), 'ac022400-0000-4000-8000-000000000002')),
  'SC003|client_id_conflict|', 'AC6: same client_id with another (routine, member) is SC003');
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000a2',
    current_setting('t.today'), 'ac022400-0000-4000-8000-000000000001')), '|', 1),
  'SC003', 'AC6: same client_id with another member is SC003');
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
    (current_setting('t.today')::date + 1)::text, 'ac022400-0000-4000-8000-000000000001')), '|', 1),
  'SC003', 'AC6: same client_id with another date is SC003');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC6: client_id conflicts write nothing');

-- 条件 7: 今日以外 ---------------------------------------------------------
-- r02 を大人 2 の担当にも足し、大人 2 の分は未押印の組として使う
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('ac022000-0000-4000-8000-00000000000a', 'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2');
select set_config('t.snap', qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), true);
set local role authenticated;
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    (current_setting('t.today')::date - 1)::text, gen_random_uuid())),
  'SC001|not_today|', 'AC7: the day before family today is SC001 not_today');
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    (current_setting('t.today')::date + 1)::text, gen_random_uuid())),
  'SC001|not_today|', 'AC7: the day after family today is SC001 not_today');
-- 端末やサーバーの暦日（UTC・東京）を送っても家族の今日でなければ拒否
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    (now() at time zone 'UTC')::date::text, gen_random_uuid())), '|', 1),
  'SC001', 'AC7: the UTC calendar date (not the family date) is SC001');
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    ((now() at time zone 'Asia/Tokyo') - interval '4 hours')::date::text, gen_random_uuid())), '|', 1),
  'SC001', 'AC7: the Tokyo 4am date (not the family date) is SC001');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC7: rejected dates write nothing');

-- 条件 8: 押せない組 ---------------------------------------------------------
set local role authenticated;
-- 担当者でない（r02 は大人 1・大人 2。子どもは担当外）
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000ac',
    current_setting('t.today'), gen_random_uuid())),
  'SC002|not_assignable|not_assignee', 'AC8: a non-assignee member is SC002 not_assignee');
-- アーカイブ済み
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000003', 'ac022200-0000-4000-8000-0000000000a1',
    current_setting('t.today'), gen_random_uuid())),
  'SC002|not_assignable|routine_archived', 'AC8: an archived routine is SC002 routine_archived');
-- 自分の家族のルーティンに別家族のメンバー
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000b1',
    current_setting('t.today'), gen_random_uuid())),
  'SC002|not_assignable|member_not_in_family', 'AC8: a member of another family is SC002 member_not_in_family');
-- 存在しないメンバー
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000001', gen_random_uuid(),
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  'SC002', 'AC8: an unknown member is SC002');
-- 別家族のルーティン（とその家族のメンバー）。家族 B の今日を渡す
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-00000000000b', 'ac022200-0000-4000-8000-0000000000b1',
    ((now() at time zone 'Asia/Tokyo') - interval '4 hours')::date::text, gen_random_uuid())),
  '42501|not_family_member|', 'AC8: a routine of another family is rejected (42501 not_family_member)');
-- 別家族のルーティンに自分の家族のメンバー
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-00000000000b', 'ac022200-0000-4000-8000-0000000000a1',
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  '42501', 'AC8: a routine of another family with own member is rejected');
-- 存在しないルーティン
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    gen_random_uuid(), 'ac022200-0000-4000-8000-0000000000a1',
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  '42501', 'AC8: an unknown routine is rejected');
-- 引数の null
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, null, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2', gen_random_uuid())), '|', 1),
  '22023', 'AC8: a null argument is 22023');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC8: rejected pairs write nothing in family A');
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000b'), 'stamps=0 ledger=0 sum=0 balance=0',
  'AC8: rejected pairs write nothing in family B');

-- 条件 9: 家族チェック -------------------------------------------------------
-- 家族 B の大人が家族 A のルーティン・メンバーを指定
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000b1', 'role', 'authenticated')::text, true);
set local role authenticated;
select is(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    current_setting('t.today'), gen_random_uuid())),
  '42501|not_family_member|', 'AC9: a user of another family cannot stamp in family A');
-- 別家族のユーザーが家族 A の既存の client_id を同じ引数で送っても再送扱いにならない
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000001', 'ac022200-0000-4000-8000-0000000000ac',
    current_setting('t.today'), 'ac022400-0000-4000-8000-000000000001')), '|', 1),
  '42501', 'AC9: a user of another family cannot replay family A client_id');
select is(split_part(qa_e002_stamp.err(format('select public.family_today(%L, now())',
    'ac022000-0000-4000-8000-00000000000a')), '|', 1),
  '42501', 'AC9: a user of another family cannot call family_today for family A');
-- 家族の無いユーザー
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000ff', 'role', 'authenticated')::text, true);
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  '42501', 'AC9: a user without a family cannot stamp');
-- sub の無い JWT
select set_config('request.jwt.claims', json_build_object('role', 'authenticated')::text, true);
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  '42501', 'AC9: a JWT without sub cannot stamp');
reset role;

-- anon
select ok(not has_function_privilege('anon', 'public.stamp(uuid, uuid, date, uuid)', 'execute'),
  'AC9: anon has no EXECUTE on stamp');
select ok(not has_function_privilege('public', 'public.stamp(uuid, uuid, date, uuid)', 'execute'),
  'AC9: PUBLIC has no EXECUTE on stamp');
set local role anon;
select set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
select is(split_part(qa_e002_stamp.err(format('select public.stamp(%L, %L, %L, %L)',
    'ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
    current_setting('t.today'), gen_random_uuid())), '|', 1),
  '42501', 'AC9: anon calling stamp is denied');
reset role;
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), current_setting('t.snap'),
  'AC9: rejected callers write nothing in family A');

-- 後片付け前の正常系: 大人 2 の r02 は今日まだ押せる（上の拒否が状態を壊していない）
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac022100-0000-4000-8000-0000000000a2', 'role', 'authenticated')::text, true);
set local role authenticated;
select is(public.stamp('ac022300-0000-4000-8000-000000000002', 'ac022200-0000-4000-8000-0000000000a2',
  current_setting('t.today')::date, 'ac022400-0000-4000-8000-000000000006') ->> 'energy_balance', '5',
  'AC3: after all rejections the next valid stamp is created with balance 5');
reset role;

-- 条件 14: 台帳と残高 -------------------------------------------------------
select is(qa_e002_stamp.snap('ac022000-0000-4000-8000-00000000000a'), 'stamps=5 ledger=5 sum=5 balance=5',
  'AC14: family A ledger sum = balance = number of stamps');
select results_eq(
  $$select s.id from public.stamps s where s.family_id = 'ac022000-0000-4000-8000-00000000000a' order by s.id$$,
  $$select l.ref_id from public.energy_ledger l where l.family_id = 'ac022000-0000-4000-8000-00000000000a' order by l.ref_id$$,
  'AC14: each stamp has exactly one ledger row (ref_id)');
select is_empty(
  $$select f.id from public.families f
    left join public.family_state s on s.family_id = f.id
    where coalesce(s.energy_balance, -1) <> (select coalesce(sum(l.amount), 0) from public.energy_ledger l where l.family_id = f.id)$$,
  'AC14: for every family, sum(energy_ledger.amount) = family_state.energy_balance');

select * from finish();
rollback;
