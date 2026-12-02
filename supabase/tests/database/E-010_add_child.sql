-- E-010-be-2: add_child（D-203 (b-1)・(d)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(39);

-- 準備 -----------------------------------------------------------------------
-- 家族 A: 大人 1（…a1）・大人 2（…a2）。家族 B: 大人（…b1）。家族 F: 7 人（大人 1 +子ども 6）。家族 G: 8 人
insert into auth.users (id, email) values
  ('e0102100-0000-4000-8000-0000000000a1', 'e010-child-a1@example.test'),
  ('e0102100-0000-4000-8000-0000000000a2', 'e010-child-a2@example.test'),
  ('e0102100-0000-4000-8000-0000000000b1', 'e010-child-b1@example.test'),
  ('e0102100-0000-4000-8000-0000000000f1', 'e010-child-f1@example.test'),
  ('e0102100-0000-4000-8000-0000000000a9', 'e010-child-g1@example.test'),
  ('e0102100-0000-4000-8000-0000000000ff', 'e010-child-nobody@example.test');

insert into public.families (id, name) values
  ('e0102000-0000-4000-8000-00000000000a', 'child A'),
  ('e0102000-0000-4000-8000-00000000000b', 'child B'),
  ('e0102000-0000-4000-8000-00000000000f', 'child F'),
  ('e0102000-0000-4000-8000-000000000009', 'child G');

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0102200-0000-4000-8000-0000000000a1', 'e0102000-0000-4000-8000-00000000000a',
   'e0102100-0000-4000-8000-0000000000a1', 'adult 1', 'preset1', 'adult'),
  ('e0102200-0000-4000-8000-0000000000a2', 'e0102000-0000-4000-8000-00000000000a',
   'e0102100-0000-4000-8000-0000000000a2', 'adult 2', 'preset2', 'adult'),
  ('e0102200-0000-4000-8000-0000000000b1', 'e0102000-0000-4000-8000-00000000000b',
   'e0102100-0000-4000-8000-0000000000b1', 'adult B', 'preset3', 'adult'),
  ('e0102200-0000-4000-8000-0000000000f1', 'e0102000-0000-4000-8000-00000000000f',
   'e0102100-0000-4000-8000-0000000000f1', 'adult F', 'preset1', 'adult'),
  ('e0102200-0000-4000-8000-0000000000a9', 'e0102000-0000-4000-8000-000000000009',
   'e0102100-0000-4000-8000-0000000000a9', 'adult G', 'preset1', 'adult');

insert into public.members (family_id, display_name, icon, role)
select 'e0102000-0000-4000-8000-00000000000f', 'kid F' || n, 'preset4', 'child' from generate_series(1, 6) n;
insert into public.members (family_id, display_name, icon, role)
select 'e0102000-0000-4000-8000-000000000009', 'kid G' || n, 'preset4', 'child' from generate_series(1, 7) n;

create function pg_temp.count_members(p_family_id uuid) returns bigint language sql as $$
  select count(*) from public.members where family_id = p_family_id;
$$;

create function pg_temp.error_of(p_sql text) returns text language plpgsql as $$
declare
  v_state text;
  v_message text;
  v_detail text;
begin
  execute p_sql;
  return 'no error';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_message = message_text, v_detail = pg_exception_detail;
  return concat_ws(' ', v_state, v_message, nullif(v_detail, ''));
end;
$$;

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- 全メンバー行のまとめ（行が増減・変化したかを見る）
create function pg_temp.members_digest() returns text language sql as $$
  select md5(string_agg(m::text, '|' order by m.id)) from public.members m;
$$;

-- 作成 -----------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
-- 前後に半角・全角スペース、タブ、改行がある名前は除いて保存する
select set_config('t.created', public.add_child(
  'e0102000-0000-4000-8000-00000000000a', E' 　\t\nたろう\n\t　 ', 'preset5',
  'e0102400-0000-4000-8000-000000000001')::text, true);
reset role;

select is(current_setting('t.created')::jsonb ->> 'outcome', 'created', 'adult adds a child: created');
select results_eq(
  $$ select family_id, role, user_id, display_name, icon, client_id from public.members
     where client_id = 'e0102400-0000-4000-8000-000000000001' $$,
  $$ values ('e0102000-0000-4000-8000-00000000000a'::uuid, 'child'::text, null::uuid, 'たろう'::text,
             'preset5'::text, 'e0102400-0000-4000-8000-000000000001'::uuid) $$,
  'adds a child: one row with role child, no user, trimmed name, icon and client_id'
);
select is(
  (select count(*)::int from public.members where family_id = 'e0102000-0000-4000-8000-00000000000a'),
  3, 'adds a child: family A has 3 members'
);
select is(
  current_setting('t.created')::jsonb -> 'member',
  (select jsonb_build_object('id', m.id, 'family_id', m.family_id, 'user_id', m.user_id,
     'display_name', m.display_name, 'icon', m.icon, 'role', m.role, 'created_at', m.created_at)
   from public.members m where m.client_id = 'e0102400-0000-4000-8000-000000000001'),
  'adds a child: returned member matches the stored row'
);
select ok(
  (select created_at <> now() from public.members where client_id = 'e0102400-0000-4000-8000-000000000001'),
  'adds a child: created_at is clock_timestamp (not the transaction start)'
);

-- 追加した子どもの分を stamp で押せる -----------------------------------------
insert into public.routines (id, family_id, title, icon, sort_order) values
  ('e0102300-0000-4000-8000-000000000001', 'e0102000-0000-4000-8000-00000000000a', 'routine', 'drop', 1);
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('e0102000-0000-4000-8000-00000000000a', 'e0102300-0000-4000-8000-000000000001',
   (current_setting('t.created')::jsonb #>> '{member,id}')::uuid);

set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select set_config('t.stamp', public.stamp(
  'e0102300-0000-4000-8000-000000000001', (current_setting('t.created')::jsonb #>> '{member,id}')::uuid,
  public.family_today('e0102000-0000-4000-8000-00000000000a', now()), 'e0102400-0000-4000-8000-0000000000e1')::text, true);
reset role;
select is(current_setting('t.stamp')::jsonb ->> 'outcome', 'created', 'adult stamps for the added child: created');

-- 再送 -----------------------------------------------------------------------
select set_config('t.digest', pg_temp.members_digest(), true);
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select set_config('t.replay', public.add_child(
  'e0102000-0000-4000-8000-00000000000a', 'たろう', 'preset5', 'e0102400-0000-4000-8000-000000000001')::text, true);
-- 空白の違いは同じ値とみなす
select set_config('t.replay2', public.add_child(
  'e0102000-0000-4000-8000-00000000000a', E'　たろう ', 'preset5', 'e0102400-0000-4000-8000-000000000001')::text, true);
reset role;

select is(current_setting('t.replay')::jsonb ->> 'outcome', 'replayed', 'same client_id and values: replayed');
select is(
  current_setting('t.replay')::jsonb -> 'member', current_setting('t.created')::jsonb -> 'member',
  'replayed: same member as the first call'
);
select is(current_setting('t.replay2')::jsonb ->> 'outcome', 'replayed', 'same client_id, name differs only by spaces: replayed');
select is(pg_temp.members_digest(), current_setting('t.digest'), 'replayed: members unchanged');

set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'じろう', 'preset5',
    'e0102400-0000-4000-8000-000000000001') $$),
  'SC003 client_id_conflict', 'same client_id with another name: SC003'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'たろう', 'preset6',
    'e0102400-0000-4000-8000-000000000001') $$),
  'SC003 client_id_conflict', 'same client_id with another icon: SC003'
);
-- 名前を update_member で変えた後に元の値で再送
select public.update_member((current_setting('t.created')::jsonb #>> '{member,id}')::uuid, 'たろう2', 'preset5');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'たろう', 'preset5',
    'e0102400-0000-4000-8000-000000000001') $$),
  'SC003 client_id_conflict', 'replay with the original values after update_member: SC003'
);
reset role;
select set_config('t.digest', pg_temp.members_digest(), true);

-- 別家族の大人が同じ client_id
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000b1');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000b', 'たろう2', 'preset5',
    'e0102400-0000-4000-8000-000000000001') $$),
  'SC003 client_id_conflict', 'another family using the same client_id: SC003'
);
reset role;
select is(pg_temp.members_digest(), current_setting('t.digest'), 'SC003 across families: nothing written');

-- 権限 -----------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000b1');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'x', 'preset1',
    'e0102400-0000-4000-8000-000000000010') $$),
  '42501 not_family_member', 'adult of another family: 42501'
);
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000ff');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'x', 'preset1',
    'e0102400-0000-4000-8000-000000000011') $$),
  '42501 not_family_member', 'logged-in user in no family: 42501'
);
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-0000000000ee', 'x', 'preset1',
    'e0102400-0000-4000-8000-000000000012') $$),
  '42501 not_family_member', 'unknown family id: 42501'
);
reset role;

set local role anon;
select set_config('t.anon', pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'x', 'preset1',
  'e0102400-0000-4000-8000-000000000013') $$), true);
reset role;
select is(current_setting('t.anon'), '42501 permission denied for function add_child', 'anon: 42501 (no EXECUTE)');
select is(pg_temp.members_digest(), current_setting('t.digest'), 'permission errors: nothing written');

-- 人数上限 -------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000f1');
select set_config('t.f8', public.add_child(
  'e0102000-0000-4000-8000-00000000000f', 'kid F7', 'preset4', 'e0102400-0000-4000-8000-000000000020')::text, true);
reset role;
select is(current_setting('t.f8')::jsonb ->> 'outcome', 'created', '7 members: add succeeds');
select is(pg_temp.count_members('e0102000-0000-4000-8000-00000000000f'), 8::bigint, '7 members: now 8');

select set_config('t.digest', pg_temp.members_digest(), true);
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a9');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-000000000009', 'new', 'preset1',
    'e0102400-0000-4000-8000-000000000021') $$),
  'SC010 member_limit', '8 members: SC010'
);
reset role;
select is(pg_temp.members_digest(), current_setting('t.digest'), 'SC010: nothing written');

-- 値の検査 -------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', E' 　\t\n ', 'preset1',
    'e0102400-0000-4000-8000-000000000030') $$),
  'SC011 invalid_value display_name', 'whitespace-only name: SC011 display_name'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', '12345678901', 'preset1',
    'e0102400-0000-4000-8000-000000000031') $$),
  'SC011 invalid_value display_name', '11-character name: SC011 display_name'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'ok', 'preset0',
    'e0102400-0000-4000-8000-000000000032') $$),
  'SC011 invalid_value icon', 'icon preset0: SC011 icon'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'ok', 'preset9',
    'e0102400-0000-4000-8000-000000000033') $$),
  'SC011 invalid_value icon', 'icon preset9: SC011 icon'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'adult 1', 'preset1',
    'e0102400-0000-4000-8000-000000000034') $$),
  'SC012 duplicate_display_name', 'name equal to an existing member: SC012'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', E'　adult 2\t', 'preset1',
    'e0102400-0000-4000-8000-000000000035') $$),
  'SC012 duplicate_display_name', 'name equal after trimming: SC012'
);
select is(
  pg_temp.error_of($$ select public.add_child(null, 'ok', 'preset1', 'e0102400-0000-4000-8000-000000000036') $$),
  '22023 invalid_argument', 'null family: 22023'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', null, 'preset1',
    'e0102400-0000-4000-8000-000000000037') $$),
  '22023 invalid_argument', 'null name: 22023'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'ok', null,
    'e0102400-0000-4000-8000-000000000038') $$),
  '22023 invalid_argument', 'null icon: 22023'
);
select is(
  pg_temp.error_of($$ select public.add_child('e0102000-0000-4000-8000-00000000000a', 'ok', 'preset1', null) $$),
  '22023 invalid_argument', 'null client_id: 22023'
);
reset role;
select is(pg_temp.members_digest(), current_setting('t.digest'), 'value errors: nothing written');

-- 10 文字（全角）は成功
set local role authenticated;
select pg_temp.sign_in('e0102100-0000-4000-8000-0000000000a1');
select set_config('t.ten', public.add_child(
  'e0102000-0000-4000-8000-00000000000a', 'あいうえおかきくけこ', 'preset8',
  'e0102400-0000-4000-8000-000000000040')::text, true);
reset role;
select is(current_setting('t.ten')::jsonb ->> 'outcome', 'created', '10 full-width characters: created');

-- 権限 -----------------------------------------------------------------------
select is(
  (select has_function_privilege('authenticated', 'public.add_child(uuid, text, text, uuid)', 'EXECUTE')
     and not has_function_privilege('anon', 'public.add_child(uuid, text, text, uuid)', 'EXECUTE')
     and not has_function_privilege('public', 'public.add_child(uuid, text, text, uuid)', 'EXECUTE')),
  true, 'add_child: EXECUTE for authenticated only'
);
select ok(
  (select p.prosecdef and exists (select 1 from unnest(p.proconfig) c where c like 'search\_path=%')
     and p.provolatile = 'v'
   from pg_proc p where p.oid = 'public.add_child(uuid, text, text, uuid)'::regprocedure),
  'add_child: security definer, volatile, search_path set'
);

-- 家族ごとの台帳 = 残高
select is(
  (select count(*)::int from public.families f
   where f.id::text like 'e0102000-%'
     and coalesce((select sum(amount) from public.energy_ledger l where l.family_id = f.id), 0)
         <> (select energy_balance from public.family_state s where s.family_id = f.id)),
  0, 'ledger sum equals energy_balance for every test family'
);

select * from finish();
rollback;
