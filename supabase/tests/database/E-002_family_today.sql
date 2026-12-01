-- E-002-be: 家族の「今日」（D-200 / D-202）。時刻はすべて引数で渡す
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values
  ('e0022100-0000-4000-8000-000000000001', 'e002-today-a@example.test'),
  ('e0022100-0000-4000-8000-000000000002', 'e002-today-b@example.test');

insert into public.families (id, name) values
  ('e0022000-0000-4000-8000-00000000000a', 'today A'),
  ('e0022000-0000-4000-8000-00000000000b', 'today B');

insert into public.members (family_id, user_id, display_name, icon, role) values
  ('e0022000-0000-4000-8000-00000000000a', 'e0022100-0000-4000-8000-000000000001', 'adult A', 'preset1', 'adult'),
  ('e0022000-0000-4000-8000-00000000000b', 'e0022100-0000-4000-8000-000000000002', 'adult B', 'preset2', 'adult');

set local role authenticated;
select set_config('request.jwt.claims',
  json_build_object('sub', 'e0022100-0000-4000-8000-000000000001', 'role', 'authenticated')::text, true);

-- Asia/Tokyo・4 時
select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 03:59+09'),
  '2026-12-01'::date, 'AC2: 03:59 JST belongs to the previous day'
);
select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 04:00+09'),
  '2026-12-02'::date, 'AC2: 04:00 JST starts the new day'
);
select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a'),
  public.family_today('e0022000-0000-4000-8000-00000000000a', now()),
  'AC2: p_at defaults to now()'
);

-- day_start_hour を変える
reset role;
update public.families set day_start_hour = 5 where id = 'e0022000-0000-4000-8000-00000000000a';
set local role authenticated;

select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 04:30+09'),
  '2026-12-01'::date, 'AC2: day_start_hour 5 keeps 04:30 JST on the previous day'
);
select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 05:00+09'),
  '2026-12-02'::date, 'AC2: day_start_hour 5 starts the new day at 05:00 JST'
);
select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 12:00+09'),
  '2026-12-02'::date, 'AC2: noon JST is the same day in Asia/Tokyo'
);

-- timezone を変える
reset role;
update public.families set timezone = 'UTC' where id = 'e0022000-0000-4000-8000-00000000000a';
set local role authenticated;

select is(
  public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 12:00+09'),
  '2026-12-01'::date, 'AC2: the same instant is the previous day in UTC'
);

-- エラー
select throws_ok(
  $$ select public.family_today('e0022000-0000-4000-8000-00000000000b', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC9: another family is rejected'
);
select throws_ok(
  $$ select public.family_today('e0022000-0000-4000-8000-0000000000ff', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC9: unknown family is rejected'
);
select set_config('request.jwt.claims',
  json_build_object('sub', 'e0022100-0000-4000-8000-000000000002', 'role', 'authenticated')::text, true);
select throws_ok(
  $$ select public.family_today('e0022000-0000-4000-8000-00000000000a', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC9: a user of another family is rejected'
);
select throws_ok(
  $$ select public.family_today(null, '2026-12-02 12:00+09') $$,
  '22023', 'invalid_argument', 'AC2: null p_family_id is rejected'
);
select throws_ok(
  $$ select public.family_today('e0022000-0000-4000-8000-00000000000b', null) $$,
  '22023', 'invalid_argument', 'AC2: explicit null p_at is rejected'
);

reset role;
select * from finish();
rollback;
