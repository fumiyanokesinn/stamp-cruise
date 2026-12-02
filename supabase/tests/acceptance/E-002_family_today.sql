-- E-002-be 受入（QA）条件 2・9（family_today 側）: 家族の「今日」（F-0201・F-0206・F-0007）
-- 時刻はすべて引数で渡す（壁時計に依存しない）
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
  ('ac021100-0000-4000-8000-0000000000a1', 'qa-e002-today-a1@example.test'),
  ('ac021100-0000-4000-8000-0000000000b1', 'qa-e002-today-b1@example.test');

-- A: Asia/Tokyo・既定の 4 時 / B: 別家族
insert into public.families (id, name) values
  ('ac021000-0000-4000-8000-00000000000a', 'qa today A');
insert into public.families (id, name, timezone, day_start_hour) values
  ('ac021000-0000-4000-8000-00000000000b', 'qa today B', 'America/New_York', 0);

insert into public.members (family_id, user_id, display_name, icon, role) values
  ('ac021000-0000-4000-8000-00000000000a', 'ac021100-0000-4000-8000-0000000000a1', 'adult A', 'preset1', 'adult'),
  ('ac021000-0000-4000-8000-00000000000b', 'ac021100-0000-4000-8000-0000000000b1', 'adult B', 'preset2', 'adult');

-- 家族 A の大人として呼ぶ
set local role authenticated;
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac021100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);

-- Asia/Tokyo・4 時
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 03:59:00+09'),
  '2026-12-01'::date, 'AC2: 03:59 JST with day_start_hour 4 is the previous day');
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 03:59:59.999+09'),
  '2026-12-01'::date, 'AC2: 03:59:59.999 JST is still the previous day');
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 04:00:00+09'),
  '2026-12-02'::date, 'AC2: 04:00 JST with day_start_hour 4 is the same day');
-- 入力のオフセットに依存しない（UTC で渡しても家族の timezone で読む）
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-01 19:00:00+00'),
  '2026-12-02'::date, 'AC2: 19:00 UTC (= 04:00 JST) is read in the family timezone');
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-01 18:59:00+00'),
  '2026-12-01'::date, 'AC2: 18:59 UTC (= 03:59 JST) is the previous day');

-- day_start_hour を 5 にする（ハードコードしていない）
reset role;
update public.families set day_start_hour = 5 where id = 'ac021000-0000-4000-8000-00000000000a';
set local role authenticated;

select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 04:30:00+09'),
  '2026-12-01'::date, 'AC2: with day_start_hour 5, 04:30 JST is the previous day');
select is(public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 05:00:00+09'),
  '2026-12-02'::date, 'AC2: with day_start_hour 5, 05:00 JST is the same day');

-- timezone もハードコードしていない（家族の大人 B が自分の家族を見る）
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac021100-0000-4000-8000-0000000000b1', 'role', 'authenticated')::text, true);
select is(public.family_today('ac021000-0000-4000-8000-00000000000b', '2026-12-02 03:00:00+00'),
  '2026-12-01'::date, 'AC2: America/New_York, 03:00 UTC (= 22:00 EST) is the previous day');
select is(public.family_today('ac021000-0000-4000-8000-00000000000b', '2026-12-02 05:00:00+00'),
  '2026-12-02'::date, 'AC2: America/New_York, 05:00 UTC (= 00:00 EST) is the same day');

-- 条件 9: 別家族のユーザーは拒否（B の大人が A の家族を指定）
select throws_ok(
  $$select public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 04:00:00+09')$$,
  '42501', null, 'AC9: a user of another family cannot call family_today for family A');

-- 家族の無いユーザー（sub が members にいない）も拒否
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac021100-0000-4000-8000-0000000000ff', 'role', 'authenticated')::text, true);
select throws_ok(
  $$select public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 04:00:00+09')$$,
  '42501', null, 'AC9: a user without a family cannot call family_today');

-- anon は実行できない
reset role;
select ok(not has_function_privilege('anon', 'public.family_today(uuid, timestamptz)', 'execute'),
  'AC9: anon has no EXECUTE on family_today');
set local role anon;
select set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
select throws_ok(
  $$select public.family_today('ac021000-0000-4000-8000-00000000000a', '2026-12-02 04:00:00+09')$$,
  '42501', null, 'AC9: anon calling family_today is denied');
reset role;
select ok(not has_function_privilege('public', 'public.family_today(uuid, timestamptz)', 'execute'),
  'AC9: PUBLIC has no EXECUTE on family_today (anon cannot inherit it)');

select * from finish();
rollback;
