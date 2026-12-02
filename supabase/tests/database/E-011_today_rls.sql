-- E-011-be-3: get_today の権限（受入条件 7 の get_today の分。F-0806。D-204 (c)(d)）
-- 42501 は「権限が無い」「RPC の家族チェック」で共通なので message まで一致させる
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

-- 準備 -----------------------------------------------------------------------
-- 家族 A（大人 A1）・家族 B（大人 B1）。N はどの家族にもいないログインユーザー
insert into auth.users (id, email) values
  ('e0113a00-0000-4000-8000-0000000000a1', 'e011-today-rls-a1@example.test'),
  ('e0113a00-0000-4000-8000-0000000000b1', 'e011-today-rls-b1@example.test'),
  ('e0113a00-0000-4000-8000-0000000000e1', 'e011-today-rls-n@example.test');

insert into public.families (id, name) values
  ('e0113b00-0000-4000-8000-00000000000a', 'today rls A'),
  ('e0113b00-0000-4000-8000-00000000000b', 'today rls B');

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0113c00-0000-4000-8000-0000000000a1', 'e0113b00-0000-4000-8000-00000000000a',
   'e0113a00-0000-4000-8000-0000000000a1', 'adult A', 'preset1', 'adult'),
  ('e0113c00-0000-4000-8000-0000000000b1', 'e0113b00-0000-4000-8000-00000000000b',
   'e0113a00-0000-4000-8000-0000000000b1', 'adult B', 'preset1', 'adult');

-- 両家族に 2026-12-02 の予定が 1 件ずつ（0 行の確認が空振りにならないように）
insert into public.routines (id, family_id, title, icon, rule, sort_order) values
  ('e0113d00-0000-4000-8000-0000000000a1', 'e0113b00-0000-4000-8000-00000000000a', 'rls A', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-01', null, null), 1),
  ('e0113d00-0000-4000-8000-0000000000b1', 'e0113b00-0000-4000-8000-00000000000b', 'rls B', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-01', null, null), 1);
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('e0113b00-0000-4000-8000-00000000000a', 'e0113d00-0000-4000-8000-0000000000a1', 'e0113c00-0000-4000-8000-0000000000a1'),
  ('e0113b00-0000-4000-8000-00000000000b', 'e0113d00-0000-4000-8000-0000000000b1', 'e0113c00-0000-4000-8000-0000000000b1');

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- 関数の定義と EXECUTE 権限 ---------------------------------------------------
select is(
  (select p.prosecdef and p.provolatile = 's' and coalesce(p.proconfig, '{}') = array['search_path=""']
   from pg_proc p where p.oid = 'public.get_today(uuid, timestamptz)'::regprocedure),
  true, 'get_today is security definer, stable and has search_path set to empty');
select is(has_function_privilege('anon', 'public.get_today(uuid, timestamptz)', 'execute'), false,
  'anon has no EXECUTE on get_today');
select is(has_function_privilege('authenticated', 'public.get_today(uuid, timestamptz)', 'execute'), true,
  'authenticated has EXECUTE on get_today');
select is(has_function_privilege('public', 'public.get_today(uuid, timestamptz)', 'execute'), false,
  'PUBLIC has no EXECUTE on get_today');

-- 自分の家族は読める（空振りでないことの確認）--------------------------------
set local role authenticated;
select pg_temp.sign_in('e0113a00-0000-4000-8000-0000000000a1');
select is(
  (select r ->> 'title' from jsonb_array_elements(
     public.get_today('e0113b00-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r),
  'rls A', 'AC7: a member reads own family''s today');

-- 別家族 ---------------------------------------------------------------------
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000b', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC7: a user of another family is rejected');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000b') $$,
  '42501', 'not_family_member', 'AC7: another family is rejected with the default p_at too');
select pg_temp.sign_in('e0113a00-0000-4000-8000-0000000000b1');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC7: the other family''s user is rejected the same way (both directions)');

-- 存在しない家族 -------------------------------------------------------------
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-0000000000ff', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC7: an unknown family is rejected (same error as another family)');

-- 家族なしのユーザー ------------------------------------------------------------
select pg_temp.sign_in('e0113a00-0000-4000-8000-0000000000e1');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC7: a logged-in user with no family is rejected');

-- ログインしていない authenticated（claims なし）-----------------------------------
select set_config('request.jwt.claims', '', true);
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2026-12-02 12:00+09') $$,
  '42501', 'not_family_member', 'AC7: authenticated without a user is rejected');

-- null ------------------------------------------------------------------------
select pg_temp.sign_in('e0113a00-0000-4000-8000-0000000000a1');
select throws_ok(
  $$ select public.get_today(null, '2026-12-02 12:00+09') $$,
  '22023', 'invalid_argument', 'AC7: null p_family_id is rejected');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', null) $$,
  '22023', 'invalid_argument', 'AC7: explicit null p_at is rejected');

-- p_at の範囲（D-206: 2000-01-01 00:00 UTC 以上、2100-01-01 00:00 UTC 未満）---------------
select lives_ok($$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2000-01-01 00:00:00+00') $$, 'D-206: the lower bound itself is accepted');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '1999-12-31 23:59:59.999999+00') $$,
  '22023', 'invalid_argument', 'D-206: just below the lower bound is rejected');
select lives_ok($$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2099-12-31 23:59:59.999999+00') $$, 'D-206: just below the upper bound is accepted');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2100-01-01 00:00:00+00') $$,
  '22023', 'invalid_argument', 'D-206: the upper bound itself is rejected');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', 'infinity') $$,
  '22023', 'invalid_argument', 'D-206: infinity is rejected');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '-infinity') $$,
  '22023', 'invalid_argument', 'D-206: -infinity is rejected');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000b', '2100-01-01 00:00:00+00') $$,
  '22023', 'invalid_argument', 'D-206: out of range p_at is rejected before the family check (above, another family)');
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000b', '1999-12-31 23:59:59.999999+00') $$,
  '22023', 'invalid_argument', 'D-206: out of range p_at is rejected before the family check (below, another family)');

-- anon -----------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
select throws_ok(
  $$ select public.get_today('e0113b00-0000-4000-8000-00000000000a', '2026-12-02 12:00+09') $$,
  '42501', 'permission denied for function get_today', 'AC7: anon cannot execute get_today');
select throws_ok(
  $$ select public.get_today(null, null) $$,
  '42501', 'permission denied for function get_today', 'AC7: anon is refused before any argument check');

-- 拒否で何も書かない・何も増えない -------------------------------------------------
reset role;
select is(
  (select (select count(*) from public.routines where family_id in
             ('e0113b00-0000-4000-8000-00000000000a', 'e0113b00-0000-4000-8000-00000000000b'))
        + (select count(*) from public.stamps where family_id in
             ('e0113b00-0000-4000-8000-00000000000a', 'e0113b00-0000-4000-8000-00000000000b'))
        + (select count(*) from public.energy_ledger where family_id in
             ('e0113b00-0000-4000-8000-00000000000a', 'e0113b00-0000-4000-8000-00000000000b'))),
  2::bigint, 'rejected calls wrote nothing (2 routines, no stamps, no ledger)');

select * from finish();
rollback;
