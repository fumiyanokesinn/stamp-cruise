-- E-002-be 受入（QA）条件 10・11: 直接書き込みの拒否と読み取りの範囲（F-0007・F-0206・F-0207）
begin;
create extension if not exists pgtap with schema extensions;
select plan(72);

create schema qa_e002_rls;
grant usage on schema qa_e002_rls to authenticated, anon;

-- 呼んだロールの権限・RLS で数える（security invoker）
create function qa_e002_rls.cnt(p_table text, p_family uuid) returns int language plpgsql as $$
declare v int;
begin
  execute format('select count(*) from public.%I where %I = $1', p_table,
    case when p_table = 'families' then 'id' else 'family_id' end) into v using p_family;
  return v;
end;
$$;
create function qa_e002_rls.cnt_all(p_table text) returns int language plpgsql as $$
declare v int;
begin
  execute format('select count(*) from public.%I', p_table) into v;
  return v;
end;
$$;
grant execute on all functions in schema qa_e002_rls to authenticated, anon;

-- 準備: 家族 A（大人 + 子ども、押印 2 件）・家族 B（大人、押印 1 件） -----------
insert into auth.users (id, email) values
  ('ac023100-0000-4000-8000-0000000000a1', 'qa-e002-rls-a1@example.test'),
  ('ac023100-0000-4000-8000-0000000000b1', 'qa-e002-rls-b1@example.test'),
  ('ac023100-0000-4000-8000-0000000000ff', 'qa-e002-rls-nofamily@example.test');

insert into public.families (id, name, timezone, day_start_hour) values
  ('ac023000-0000-4000-8000-00000000000a', 'qa rls A', 'Asia/Tokyo', 4),
  ('ac023000-0000-4000-8000-00000000000b', 'qa rls B', 'Asia/Tokyo', 4);

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('ac023200-0000-4000-8000-0000000000a1', 'ac023000-0000-4000-8000-00000000000a',
   'ac023100-0000-4000-8000-0000000000a1', 'adult A', 'preset1', 'adult'),
  ('ac023200-0000-4000-8000-0000000000ac', 'ac023000-0000-4000-8000-00000000000a',
   null, 'child A', 'preset2', 'child'),
  ('ac023200-0000-4000-8000-0000000000b1', 'ac023000-0000-4000-8000-00000000000b',
   'ac023100-0000-4000-8000-0000000000b1', 'adult B', 'preset3', 'adult');

insert into public.routines (id, family_id, title, icon, sort_order, archived_at) values
  ('ac023300-0000-4000-8000-0000000000a1', 'ac023000-0000-4000-8000-00000000000a', 'A1', 'drop', 1, null),
  ('ac023300-0000-4000-8000-0000000000a2', 'ac023000-0000-4000-8000-00000000000a', 'A2 archived', 'book', 2, now()),
  ('ac023300-0000-4000-8000-0000000000b1', 'ac023000-0000-4000-8000-00000000000b', 'B1', 'drop', 1, null),
  -- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやること（A3 は大人 A・こども A、B2 は大人 B が担当）を足す
  ('ac023300-0000-4000-8000-0000000000a3', 'ac023000-0000-4000-8000-00000000000a', 'A3 unstamped', 'drop', 3, null),
  ('ac023300-0000-4000-8000-0000000000b2', 'ac023000-0000-4000-8000-00000000000b', 'B2 unstamped', 'drop', 2, null);

insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a1', 'ac023200-0000-4000-8000-0000000000a1'),
  ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a1', 'ac023200-0000-4000-8000-0000000000ac'),
  ('ac023000-0000-4000-8000-00000000000b', 'ac023300-0000-4000-8000-0000000000b1', 'ac023200-0000-4000-8000-0000000000b1'),
  ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a3', 'ac023200-0000-4000-8000-0000000000a1'),
  ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a3', 'ac023200-0000-4000-8000-0000000000ac'),
  ('ac023000-0000-4000-8000-00000000000b', 'ac023300-0000-4000-8000-0000000000b2', 'ac023200-0000-4000-8000-0000000000b1');

-- 押印は RPC で作る（台帳・残高も揃う）
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select public.stamp('ac023300-0000-4000-8000-0000000000a1', m,
  public.family_today('ac023000-0000-4000-8000-00000000000a', now()), gen_random_uuid())
from unnest(array['ac023200-0000-4000-8000-0000000000a1', 'ac023200-0000-4000-8000-0000000000ac']::uuid[]) as m;
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000b1', 'role', 'authenticated')::text, true);
select public.stamp('ac023300-0000-4000-8000-0000000000b1', 'ac023200-0000-4000-8000-0000000000b1',
  public.family_today('ac023000-0000-4000-8000-00000000000b', now()), gen_random_uuid());
reset role;

-- 期待値（postgres で数える）
select set_config('t.a_' || t, qa_e002_rls.cnt(t, 'ac023000-0000-4000-8000-00000000000a')::text, true),
       set_config('t.b_' || t, qa_e002_rls.cnt(t, 'ac023000-0000-4000-8000-00000000000b')::text, true)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;

select ok(current_setting('t.a_' || t)::int > 0 and current_setting('t.b_' || t)::int > 0,
  'setup: both families have rows in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;

-- 条件 11: 家族 A の大人は自分の家族の行だけ読める -------------------------------
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
-- 全件を数えても家族 A の行数と一致する（seed など他の家族の行が混ざらない）
select is(qa_e002_rls.cnt_all(t), current_setting('t.a_' || t)::int,
  'AC11: family A member sees exactly own family rows in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;
select is(qa_e002_rls.cnt(t, 'ac023000-0000-4000-8000-00000000000b'), 0,
  'AC11: family A member sees 0 rows of family B in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;
select is((select count(*)::int from public.routines where archived_at is not null), 1,
  'AC11: archived routines of own family are readable');

-- 家族 B の大人
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000b1', 'role', 'authenticated')::text, true);
select is(qa_e002_rls.cnt_all(t), current_setting('t.b_' || t)::int,
  'AC11: family B member sees exactly own family rows in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;

-- 家族の無いユーザー
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000ff', 'role', 'authenticated')::text, true);
select is(qa_e002_rls.cnt_all(t), 0, 'AC11: a user without a family sees 0 rows in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;
reset role;

-- anon
set local role anon;
select set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
select is(qa_e002_rls.cnt_all(t), 0, 'AC11: anon sees 0 rows in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;
reset role;

-- 条件 10: authenticated（家族 A の大人）の直接書き込みは全部 42501 ---------------
-- 文は権限が無ければ成功するもの（制約違反で落ちない）にする
select set_config('request.jwt.claims',
  json_build_object('sub', 'ac023100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;

select throws_ok($$insert into public.families (name) values ('qa direct')$$,
  '42501', null, 'AC10: INSERT families is denied');
select throws_ok($$update public.families set name = 'qa hacked' where id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: UPDATE families is denied');
select throws_ok($$delete from public.families where id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: DELETE families is denied');

select throws_ok($$insert into public.members (family_id, display_name, icon, role)
    values ('ac023000-0000-4000-8000-00000000000a', 'qa kid', 'preset4', 'child')$$,
  '42501', null, 'AC10: INSERT members is denied');
select throws_ok($$update public.members set display_name = 'qa' where id = 'ac023200-0000-4000-8000-0000000000ac'$$,
  '42501', null, 'AC10: UPDATE members is denied');
select throws_ok($$delete from public.members where id = 'ac023200-0000-4000-8000-0000000000ac'$$,
  '42501', null, 'AC10: DELETE members is denied');

select throws_ok($$insert into public.routines (family_id, title, icon, sort_order)
    values ('ac023000-0000-4000-8000-00000000000a', 'qa', 'drop', 9)$$,
  '42501', null, 'AC10: INSERT routines is denied');
select throws_ok($$update public.routines set archived_at = null where id = 'ac023300-0000-4000-8000-0000000000a2'$$,
  '42501', null, 'AC10: UPDATE routines is denied');
select throws_ok($$delete from public.routines where id = 'ac023300-0000-4000-8000-0000000000a2'$$,
  '42501', null, 'AC10: DELETE routines is denied');

select throws_ok($$insert into public.routine_assignees (family_id, routine_id, member_id)
    values ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a2', 'ac023200-0000-4000-8000-0000000000a1')$$,
  '42501', null, 'AC10: INSERT routine_assignees is denied');
select throws_ok($$update public.routine_assignees set member_id = member_id where routine_id = 'ac023300-0000-4000-8000-0000000000a1'$$,
  '42501', null, 'AC10: UPDATE routine_assignees is denied');
select throws_ok($$delete from public.routine_assignees where routine_id = 'ac023300-0000-4000-8000-0000000000a1'$$,
  '42501', null, 'AC10: DELETE routine_assignees is denied');

select throws_ok(format($$insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
    values ('ac023000-0000-4000-8000-00000000000a', 'ac023300-0000-4000-8000-0000000000a1',
            'ac023200-0000-4000-8000-0000000000a1', %L, gen_random_uuid(), 'ac023200-0000-4000-8000-0000000000a1')$$,
    (current_date - 30)::text),
  '42501', null, 'AC10: INSERT stamps is denied');
select throws_ok($$update public.stamps set date = date - 1 where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: UPDATE stamps is denied');
select throws_ok($$delete from public.stamps where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: DELETE stamps is denied');

select throws_ok($$insert into public.energy_ledger (family_id, amount, reason)
    values ('ac023000-0000-4000-8000-00000000000a', 100, 'stamp')$$,
  '42501', null, 'AC10: INSERT energy_ledger is denied');
select throws_ok($$update public.energy_ledger set amount = 100 where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: UPDATE energy_ledger is denied');
select throws_ok($$delete from public.energy_ledger where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: DELETE energy_ledger is denied');

select throws_ok($$insert into public.family_state (family_id, energy_balance)
    values ('ac023000-0000-4000-8000-00000000000a', 100) on conflict (family_id) do update set energy_balance = 100$$,
  '42501', null, 'AC10: INSERT (upsert) family_state is denied');
select throws_ok($$update public.family_state set energy_balance = 100 where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: UPDATE family_state is denied');
select throws_ok($$delete from public.family_state where family_id = 'ac023000-0000-4000-8000-00000000000a'$$,
  '42501', null, 'AC10: DELETE family_state is denied');
reset role;

-- 拒否の後も家族 A の状態は元のまま
select is(qa_e002_rls.cnt(t, 'ac023000-0000-4000-8000-00000000000a'), current_setting('t.a_' || t)::int,
  'AC10: family A row count unchanged in ' || t)
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;
select is((select energy_balance from public.family_state where family_id = 'ac023000-0000-4000-8000-00000000000a'), 2,
  'AC10: family A balance unchanged (2)');

select * from finish();
rollback;
