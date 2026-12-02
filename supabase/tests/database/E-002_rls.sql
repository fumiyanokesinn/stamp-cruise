-- E-002-be: 家族チェック・直接書き込みの拒否・読み取りの分離（受入条件 9〜11。D-200 / D-201）
-- 42501 は「権限が無い」「RLS 違反」「RPC の家族チェック」で共通なので、message まで一致させる
begin;
create extension if not exists pgtap with schema extensions;
select plan(51);

-- 準備 -----------------------------------------------------------------------
-- 家族 A: 大人（…a1）・こども（…a3）。家族 B: 大人（…b1）・こども（…b3）
insert into auth.users (id, email) values
  ('e0024100-0000-4000-8000-0000000000a1', 'e002-rls-a1@example.test'),
  ('e0024100-0000-4000-8000-0000000000b1', 'e002-rls-b1@example.test');

insert into public.families (id, name) values
  ('e0024000-0000-4000-8000-00000000000a', 'rls A'),
  ('e0024000-0000-4000-8000-00000000000b', 'rls B');

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0024200-0000-4000-8000-0000000000a1', 'e0024000-0000-4000-8000-00000000000a',
   'e0024100-0000-4000-8000-0000000000a1', 'adult A', 'preset1', 'adult'),
  ('e0024200-0000-4000-8000-0000000000a3', 'e0024000-0000-4000-8000-00000000000a',
   null, 'child A', 'preset3', 'child'),
  ('e0024200-0000-4000-8000-0000000000b1', 'e0024000-0000-4000-8000-00000000000b',
   'e0024100-0000-4000-8000-0000000000b1', 'adult B', 'preset2', 'adult'),
  ('e0024200-0000-4000-8000-0000000000b3', 'e0024000-0000-4000-8000-00000000000b',
   null, 'child B', 'preset3', 'child');

insert into public.routines (id, family_id, title, icon, sort_order) values
  ('e0024300-0000-4000-8000-0000000000a1', 'e0024000-0000-4000-8000-00000000000a', 'rls A', 'drop', 1),
  ('e0024300-0000-4000-8000-0000000000b1', 'e0024000-0000-4000-8000-00000000000b', 'rls B', 'book', 1),
  -- E-012-be-1: 押される子どもが全達成にならないよう、押す間だけ未押印のやること（…a2・…b2）を足す（下で消す。D-207 (g)）
  ('e0024300-0000-4000-8000-0000000000a2', 'e0024000-0000-4000-8000-00000000000a', 'rls A unstamped', 'drop', 2),
  ('e0024300-0000-4000-8000-0000000000b2', 'e0024000-0000-4000-8000-00000000000b', 'rls B unstamped', 'book', 2);

insert into public.routine_assignees (family_id, routine_id, member_id)
select r.family_id, r.id, m.id
from public.routines r
join public.members m on m.family_id = r.family_id
where r.family_id in ('e0024000-0000-4000-8000-00000000000a', 'e0024000-0000-4000-8000-00000000000b')
  and r.sort_order = 1;

-- 押す間だけ、子どもの分の未押印のやること（…a2・…b2）を持たせる
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('e0024000-0000-4000-8000-00000000000a', 'e0024300-0000-4000-8000-0000000000a2', 'e0024200-0000-4000-8000-0000000000a3'),
  ('e0024000-0000-4000-8000-00000000000b', 'e0024300-0000-4000-8000-0000000000b2', 'e0024200-0000-4000-8000-0000000000b3');

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- 各家族の大人として子どもの分を押す（stamps と energy_ledger を 1 行ずつ作る）
set local role authenticated;
select pg_temp.sign_in('e0024100-0000-4000-8000-0000000000a1');
select public.stamp(
  'e0024300-0000-4000-8000-0000000000a1', 'e0024200-0000-4000-8000-0000000000a3',
  public.family_today('e0024000-0000-4000-8000-00000000000a'), 'e0024400-0000-4000-8000-0000000000a1');
select pg_temp.sign_in('e0024100-0000-4000-8000-0000000000b1');
select public.stamp(
  'e0024300-0000-4000-8000-0000000000b1', 'e0024200-0000-4000-8000-0000000000b3',
  public.family_today('e0024000-0000-4000-8000-00000000000b'), 'e0024400-0000-4000-8000-0000000000b1');
-- 受入条件 9 で別家族が呼ぶときの引数（A の「今日」は B のユーザーには取れない）
select pg_temp.sign_in('e0024100-0000-4000-8000-0000000000a1');
select set_config('t.today_a', public.family_today('e0024000-0000-4000-8000-00000000000a')::text, true);
reset role;

-- 押した直後に消す（件数は元のまま。ボーナスは付いていない）
delete from public.routine_assignees where routine_id in
  ('e0024300-0000-4000-8000-0000000000a2', 'e0024300-0000-4000-8000-0000000000b2');
delete from public.routines where id in
  ('e0024300-0000-4000-8000-0000000000a2', 'e0024300-0000-4000-8000-0000000000b2');

-- 0 行の確認が空振りにならないよう、両家族の全テーブルに行があることを postgres で見る
create function pg_temp.rows_of(p_family_id uuid) returns text language sql as $$
  select format('families=%s members=%s routines=%s routine_assignees=%s stamps=%s energy_ledger=%s family_state=%s',
    (select count(*) from public.families where id = p_family_id),
    (select count(*) from public.members where family_id = p_family_id),
    (select count(*) from public.routines where family_id = p_family_id),
    (select count(*) from public.routine_assignees where family_id = p_family_id),
    (select count(*) from public.stamps where family_id = p_family_id),
    (select count(*) from public.energy_ledger where family_id = p_family_id),
    (select count(*) from public.family_state where family_id = p_family_id));
$$;

select is(
  pg_temp.rows_of('e0024000-0000-4000-8000-00000000000a'),
  'families=1 members=2 routines=1 routine_assignees=2 stamps=1 energy_ledger=1 family_state=1',
  'setup: family A has rows in all 7 tables'
);
select is(
  pg_temp.rows_of('e0024000-0000-4000-8000-00000000000b'),
  'families=1 members=2 routines=1 routine_assignees=2 stamps=1 energy_ledger=1 family_state=1',
  'setup: family B has rows in all 7 tables'
);

-- AC9: 他家族と anon は RPC を呼べない ---------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0024100-0000-4000-8000-0000000000b1');

select throws_ok(
  $$ select public.stamp('e0024300-0000-4000-8000-0000000000a1', 'e0024200-0000-4000-8000-0000000000a3',
       current_setting('t.today_a')::date, 'e0024400-0000-4000-8000-0000000000b2') $$,
  '42501', 'not_family_member', 'AC9: adult of family B cannot stamp a routine of family A'
);
select throws_ok(
  $$ select public.family_today('e0024000-0000-4000-8000-00000000000a') $$,
  '42501', 'not_family_member', 'AC9: adult of family B cannot call family_today for family A'
);

reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);

select throws_ok(
  $$ select public.stamp('e0024300-0000-4000-8000-0000000000a1', 'e0024200-0000-4000-8000-0000000000a3',
       current_setting('t.today_a')::date, 'e0024400-0000-4000-8000-0000000000c1') $$,
  '42501', 'permission denied for function stamp', 'AC9: anon cannot execute stamp'
);
select throws_ok(
  $$ select public.family_today('e0024000-0000-4000-8000-00000000000a') $$,
  '42501', 'permission denied for function family_today', 'AC9: anon cannot execute family_today'
);

-- AC11: anon はエラーではなく 0 行（D-200） ----------------------------------
select is_empty('select * from public.families', 'AC11: anon reads no families');
select is_empty('select * from public.members', 'AC11: anon reads no members');
select is_empty('select * from public.routines', 'AC11: anon reads no routines');
select is_empty('select * from public.routine_assignees', 'AC11: anon reads no routine_assignees');
select is_empty('select * from public.stamps', 'AC11: anon reads no stamps');
select is_empty('select * from public.energy_ledger', 'AC11: anon reads no energy_ledger');
select is_empty('select * from public.family_state', 'AC11: anon reads no family_state');

-- AC11: 家族 A の大人は自分の家族の行だけ読める ------------------------------
reset role;
set local role authenticated;
select pg_temp.sign_in('e0024100-0000-4000-8000-0000000000a1');

-- 絞り込みなしの件数が作った数と一致する（seed や他の家族の行が混ざらない）
select is((select count(*) from public.families), 1::bigint, 'AC11: adult A reads exactly its families row');
select is((select count(*) from public.members), 2::bigint, 'AC11: adult A reads exactly its members');
select is((select count(*) from public.routines), 1::bigint, 'AC11: adult A reads exactly its routines');
select is((select count(*) from public.routine_assignees), 2::bigint, 'AC11: adult A reads exactly its routine_assignees');
select is((select count(*) from public.stamps), 1::bigint, 'AC11: adult A reads exactly its stamps');
select is((select count(*) from public.energy_ledger), 1::bigint, 'AC11: adult A reads exactly its energy_ledger');
select is((select count(*) from public.family_state), 1::bigint, 'AC11: adult A reads exactly its family_state');

select is_empty(
  $$ select * from public.families where id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no families row of family B'
);
select is_empty(
  $$ select * from public.members where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no members of family B'
);
select is_empty(
  $$ select * from public.routines where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no routines of family B'
);
select is_empty(
  $$ select * from public.routine_assignees where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no routine_assignees of family B'
);
select is_empty(
  $$ select * from public.stamps where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no stamps of family B'
);
select is_empty(
  $$ select * from public.energy_ledger where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no energy_ledger of family B'
);
select is_empty(
  $$ select * from public.family_state where family_id = 'e0024000-0000-4000-8000-00000000000b' $$,
  'AC11: adult A reads no family_state of family B'
);

-- is_family_member -----------------------------------------------------------
select is(
  public.is_family_member('e0024000-0000-4000-8000-00000000000a'), true,
  'is_family_member: true for own family'
);
select is(
  public.is_family_member('e0024000-0000-4000-8000-00000000000b'), false,
  'is_family_member: false for another family'
);

-- AC10: 自分の家族の行でも直接書き込めない（RLS ではなく権限で止まる） --------
-- families
select throws_ok(
  $$ insert into public.families (name) values ('direct') $$,
  '42501', 'permission denied for table families', 'AC10: no direct insert into families'
);
select throws_ok(
  $$ update public.families set name = 'direct' where id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table families', 'AC10: no direct update of families'
);
select throws_ok(
  $$ delete from public.families where id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table families', 'AC10: no direct delete from families'
);
-- members
select throws_ok(
  $$ insert into public.members (family_id, display_name, icon, role)
     values ('e0024000-0000-4000-8000-00000000000a', 'direct', 'preset4', 'child') $$,
  '42501', 'permission denied for table members', 'AC10: no direct insert into members'
);
select throws_ok(
  $$ update public.members set display_name = 'direct' where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table members', 'AC10: no direct update of members'
);
select throws_ok(
  $$ delete from public.members where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table members', 'AC10: no direct delete from members'
);
-- routines
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, sort_order)
     values ('e0024000-0000-4000-8000-00000000000a', 'direct', 'drop', 2) $$,
  '42501', 'permission denied for table routines', 'AC10: no direct insert into routines'
);
select throws_ok(
  $$ update public.routines set title = 'direct' where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table routines', 'AC10: no direct update of routines'
);
select throws_ok(
  $$ delete from public.routines where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table routines', 'AC10: no direct delete from routines'
);
-- routine_assignees
select throws_ok(
  $$ insert into public.routine_assignees (family_id, routine_id, member_id)
     values ('e0024000-0000-4000-8000-00000000000a', 'e0024300-0000-4000-8000-0000000000a1',
             'e0024200-0000-4000-8000-0000000000a1') $$,
  '42501', 'permission denied for table routine_assignees', 'AC10: no direct insert into routine_assignees'
);
select throws_ok(
  $$ update public.routine_assignees set member_id = member_id
     where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table routine_assignees', 'AC10: no direct update of routine_assignees'
);
select throws_ok(
  $$ delete from public.routine_assignees where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table routine_assignees', 'AC10: no direct delete from routine_assignees'
);
-- stamps
select throws_ok(
  $$ insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
     values ('e0024000-0000-4000-8000-00000000000a', 'e0024300-0000-4000-8000-0000000000a1',
             'e0024200-0000-4000-8000-0000000000a1', current_setting('t.today_a')::date,
             'e0024400-0000-4000-8000-0000000000a2', 'e0024200-0000-4000-8000-0000000000a1') $$,
  '42501', 'permission denied for table stamps', 'AC10: no direct insert into stamps'
);
select throws_ok(
  $$ update public.stamps set date = date - 1 where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table stamps', 'AC10: no direct update of stamps'
);
select throws_ok(
  $$ delete from public.stamps where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table stamps', 'AC10: no direct delete from stamps'
);
-- energy_ledger
select throws_ok(
  $$ insert into public.energy_ledger (family_id, amount, reason)
     values ('e0024000-0000-4000-8000-00000000000a', 100, 'stamp') $$,
  '42501', 'permission denied for table energy_ledger', 'AC10: no direct insert into energy_ledger'
);
select throws_ok(
  $$ update public.energy_ledger set amount = 100 where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table energy_ledger', 'AC10: no direct update of energy_ledger'
);
select throws_ok(
  $$ delete from public.energy_ledger where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table energy_ledger', 'AC10: no direct delete from energy_ledger'
);
-- family_state
select throws_ok(
  $$ insert into public.family_state (family_id) values ('e0024000-0000-4000-8000-00000000000a') $$,
  '42501', 'permission denied for table family_state', 'AC10: no direct insert into family_state'
);
select throws_ok(
  $$ update public.family_state set energy_balance = 100 where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table family_state', 'AC10: no direct update of family_state'
);
select throws_ok(
  $$ delete from public.family_state where family_id = 'e0024000-0000-4000-8000-00000000000a' $$,
  '42501', 'permission denied for table family_state', 'AC10: no direct delete from family_state'
);

reset role;

-- D-201 (4): 台帳の合計と残高の一致
select results_eq(
  $$ select s.energy_balance,
            (select coalesce(sum(l.amount), 0)::integer from public.energy_ledger l where l.family_id = s.family_id)
     from public.family_state s
     where s.family_id in ('e0024000-0000-4000-8000-00000000000a', 'e0024000-0000-4000-8000-00000000000b') $$,
  $$ values (1, 1), (1, 1) $$,
  'invariant: energy_balance equals the ledger sum for both families'
);

select * from finish();
rollback;
