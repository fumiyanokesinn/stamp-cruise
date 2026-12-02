-- E-010-be: 読み取りの分離・自分の家族 id とメンバー id の経路・直接書き込みの拒否
-- （受入条件 3・8。D-203 (e) / D-200 / D-201）
begin;
create extension if not exists pgtap with schema extensions;
select plan(39);

-- 準備 -----------------------------------------------------------------------
-- 家族 A: 大人 a1・a2、子ども a3。家族 B: 大人 b1。どの家族にもいないユーザー n1
insert into auth.users (id, email) values
  ('e0105100-0000-4000-8000-0000000000a1', 'e010-rls-a1@example.test'),
  ('e0105100-0000-4000-8000-0000000000a2', 'e010-rls-a2@example.test'),
  ('e0105100-0000-4000-8000-0000000000b1', 'e010-rls-b1@example.test'),
  ('e0105100-0000-4000-8000-0000000000c1', 'e010-rls-n1@example.test');

insert into public.families (id, name) values
  ('e0105000-0000-4000-8000-00000000000a', 'e010 rls A'),
  ('e0105000-0000-4000-8000-00000000000b', 'e010 rls B');

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0105200-0000-4000-8000-0000000000a1', 'e0105000-0000-4000-8000-00000000000a',
   'e0105100-0000-4000-8000-0000000000a1', 'adult A1', 'preset1', 'adult'),
  ('e0105200-0000-4000-8000-0000000000a2', 'e0105000-0000-4000-8000-00000000000a',
   'e0105100-0000-4000-8000-0000000000a2', 'adult A2', 'preset2', 'adult'),
  ('e0105200-0000-4000-8000-0000000000a3', 'e0105000-0000-4000-8000-00000000000a',
   null, 'child A3', 'preset3', 'child'),
  ('e0105200-0000-4000-8000-0000000000b1', 'e0105000-0000-4000-8000-00000000000b',
   'e0105100-0000-4000-8000-0000000000b1', 'adult B1', 'preset4', 'adult');

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- 0 行の確認が空振りにならないよう、両家族の行があることを postgres で見る
select is(
  (select format('families=%s members=%s family_state=%s',
    (select count(*) from public.families where id = 'e0105000-0000-4000-8000-00000000000a'),
    (select count(*) from public.members where family_id = 'e0105000-0000-4000-8000-00000000000a'),
    (select count(*) from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000a'))),
  'families=1 members=3 family_state=1', 'setup: family A has rows'
);
select is(
  (select format('families=%s members=%s family_state=%s',
    (select count(*) from public.families where id = 'e0105000-0000-4000-8000-00000000000b'),
    (select count(*) from public.members where family_id = 'e0105000-0000-4000-8000-00000000000b'),
    (select count(*) from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000b'))),
  'families=1 members=1 family_state=1', 'setup: family B has rows'
);

-- anon: 3 テーブルとも 0 行 --------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '', true);
select is_empty('select * from public.families', 'anon reads no families');
select is_empty('select * from public.members', 'anon reads no members');
select is_empty('select * from public.family_state', 'anon reads no family_state');

-- どの家族にもいないログインユーザー: 3 テーブルとも 0 行 ----------------------
reset role;
set local role authenticated;
select pg_temp.sign_in('e0105100-0000-4000-8000-0000000000c1');
select is_empty('select * from public.families', 'no-family user reads no families');
select is_empty('select * from public.members', 'no-family user reads no members');
select is_empty('select * from public.family_state', 'no-family user reads no family_state');
-- 自分の家族 id・メンバー id の経路は 0 行
select is_empty(
  'select id, family_id from public.members where user_id = auth.uid()',
  'no-family user gets no own member row'
);

-- 家族 A の大人（a1）-----------------------------------------------------------
select pg_temp.sign_in('e0105100-0000-4000-8000-0000000000a1');
select is((select count(*) from public.families), 1::bigint, 'adult A1 reads exactly 1 families row');
select is((select id from public.families), 'e0105000-0000-4000-8000-00000000000a'::uuid, 'adult A1 families row is A');
select is((select count(*) from public.members), 3::bigint, 'adult A1 reads exactly 3 members rows');
select is(
  (select count(*) from public.members where family_id = 'e0105000-0000-4000-8000-00000000000a'),
  3::bigint, 'adult A1 members rows are all of A'
);
select is((select count(*) from public.family_state), 1::bigint, 'adult A1 reads exactly 1 family_state row');
select is_empty(
  $$ select * from public.families where id = 'e0105000-0000-4000-8000-00000000000b' $$,
  'adult A1 reads no families row of B'
);
select is_empty(
  $$ select * from public.members where family_id = 'e0105000-0000-4000-8000-00000000000b' $$,
  'adult A1 reads no members of B'
);
select is_empty(
  $$ select * from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000b' $$,
  'adult A1 reads no family_state of B'
);
-- 自分の家族 id・メンバー id の経路（D-203 (e)）
select results_eq(
  'select id, family_id from public.members where user_id = auth.uid()',
  $$ values ('e0105200-0000-4000-8000-0000000000a1'::uuid, 'e0105000-0000-4000-8000-00000000000a'::uuid) $$,
  'adult A1 gets exactly its own member id and family id'
);

-- 家族 A の大人（a2）-----------------------------------------------------------
select pg_temp.sign_in('e0105100-0000-4000-8000-0000000000a2');
select is((select count(*) from public.families), 1::bigint, 'adult A2 reads exactly 1 families row');
select is((select count(*) from public.members), 3::bigint, 'adult A2 reads exactly 3 members rows');
select results_eq(
  'select id, family_id from public.members where user_id = auth.uid()',
  $$ values ('e0105200-0000-4000-8000-0000000000a2'::uuid, 'e0105000-0000-4000-8000-00000000000a'::uuid) $$,
  'adult A2 gets exactly its own member id and family id'
);

-- 家族 B の大人（b1）: A の逆 --------------------------------------------------
select pg_temp.sign_in('e0105100-0000-4000-8000-0000000000b1');
select is((select count(*) from public.families), 1::bigint, 'adult B1 reads exactly 1 families row');
select is((select id from public.families), 'e0105000-0000-4000-8000-00000000000b'::uuid, 'adult B1 families row is B');
select is((select count(*) from public.members), 1::bigint, 'adult B1 reads exactly 1 members row');
select is((select count(*) from public.family_state), 1::bigint, 'adult B1 reads exactly 1 family_state row');
select is_empty(
  $$ select * from public.families where id = 'e0105000-0000-4000-8000-00000000000a' $$,
  'adult B1 reads no families row of A'
);
select is_empty(
  $$ select * from public.members where family_id = 'e0105000-0000-4000-8000-00000000000a' $$,
  'adult B1 reads no members of A'
);
select is_empty(
  $$ select * from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000a' $$,
  'adult B1 reads no family_state of A'
);
select results_eq(
  'select id, family_id from public.members where user_id = auth.uid()',
  $$ values ('e0105200-0000-4000-8000-0000000000b1'::uuid, 'e0105000-0000-4000-8000-00000000000b'::uuid) $$,
  'adult B1 gets exactly its own member id and family id'
);

-- 直接書き込みの拒否: 自分の家族の行に対しても止まる（家族 A の大人 a1）---------
select pg_temp.sign_in('e0105100-0000-4000-8000-0000000000a1');
select throws_ok(
  $$ insert into public.families (name) values ('direct') $$,
  '42501', 'permission denied for table families', 'no direct insert into families'
);
select throws_ok(
  $$ update public.families set name = 'direct' where id = 'e0105000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table families', 'no direct update of own families row'
);
select throws_ok(
  $$ delete from public.families where id = 'e0105000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table families', 'no direct delete of own families row'
);
select throws_ok(
  $$ insert into public.members (family_id, display_name, icon, role)
     values ('e0105000-0000-4000-8000-00000000000a', 'direct', 'preset5', 'child') $$,
  '42501', 'permission denied for table members', 'no direct insert into members'
);
select throws_ok(
  $$ update public.members set display_name = 'direct' where id = 'e0105200-0000-4000-8000-0000000000a1' $$,
  '42501', 'permission denied for table members', 'no direct update of own members row'
);
select throws_ok(
  $$ delete from public.members where id = 'e0105200-0000-4000-8000-0000000000a3' $$,
  '42501', 'permission denied for table members', 'no direct delete of own family members row'
);
select throws_ok(
  $$ insert into public.family_state (family_id) values ('e0105000-0000-4000-8000-00000000000a') $$,
  '42501', 'permission denied for table family_state', 'no direct insert into family_state'
);
select throws_ok(
  $$ update public.family_state set energy_balance = 100 where family_id = 'e0105000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table family_state', 'no direct update of own family_state'
);
select throws_ok(
  $$ delete from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table family_state', 'no direct delete of own family_state'
);

-- 拒否された書き込みで postgres から見た行が変わっていない ----------------------
reset role;
select is(
  (select format('%s|%s|%s|%s',
    (select name from public.families where id = 'e0105000-0000-4000-8000-00000000000a'),
    (select count(*) from public.members where family_id = 'e0105000-0000-4000-8000-00000000000a'),
    (select display_name from public.members where id = 'e0105200-0000-4000-8000-0000000000a1'),
    (select energy_balance from public.family_state where family_id = 'e0105000-0000-4000-8000-00000000000a'))),
  'e010 rls A|3|adult A1|0', 'rows of family A are unchanged after the denied writes'
);

select * from finish();
rollback;
