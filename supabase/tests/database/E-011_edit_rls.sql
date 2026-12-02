-- E-011-be-2: 編集の RPC の権限と直接書き込みの拒否（D-204 (d)。受入条件 7・15。F-0806・F-0810）
-- get_today の権限は E-011-be-3。別家族・家族なしのユーザー・anon、routines と routine_assignees への直接の INSERT・UPDATE・DELETE
begin;
create extension if not exists pgtap with schema extensions;
select plan(43);

-- 準備 -----------------------------------------------------------------------
-- ID は名前で引く（pg_temp.id）。ユーザー u*・家族 f*・メンバー m*
create temp table ids (name text primary key, id uuid not null);
create function pg_temp.id(p_name text) returns uuid language sql stable as $$
  select i.id from pg_temp.ids i where i.name = p_name;
$$;
-- クライアント ID は番号から作る
create function pg_temp.k(p_n integer) returns uuid language sql immutable as $$
  select ('e0000000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid;
$$;

-- このファイルの家族の全テーブルの内容（全列）。postgres の権限で読む（RLS に隠されない）
create function pg_temp.digest() returns text language sql security definer set search_path = '' as $$
  select md5(concat_ws('#',
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.routines t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.routine_id, t.member_id), '') from public.routine_assignees t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.stamps t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.energy_ledger t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.family_id), '') from public.family_state t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.members t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%'))
  ));
$$;

-- そのユーザーとして SQL（jsonb を 1 つ返す select）を実行する。エラーは {"error": "SQLSTATE message detail"} にし、
-- エラーのときに何かが書かれていたら末尾に [WROTE] を付ける（エラーのたびに何も書かれていないことの確認）
create function pg_temp.run(p_user uuid, p_sql text) returns jsonb language plpgsql as $$
declare
  v_before text := pg_temp.digest();
  v_result jsonb;
  v_state text;
  v_message text;
  v_detail text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    execute p_sql into v_result;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_message = message_text, v_detail = pg_exception_detail;
    v_result := jsonb_build_object('error', concat_ws(' ', v_state, v_message, nullif(v_detail, '')));
  end;
  execute 'reset role';
  if v_result ? 'error' and pg_temp.digest() <> v_before then
    v_result := jsonb_build_object('error', (v_result ->> 'error') || ' [WROTE]');
  end if;
  return v_result;
end;
$$;

create function pg_temp.err(p_user uuid, p_sql text) returns text language sql as $$
  select coalesce(pg_temp.run(p_user, p_sql) ->> 'error', 'no error');
$$;
-- 家族 A: 大人 uA1・uA2（メンバー mA1・mA2）と子ども mA3。家族 B: 大人 uB1（mB1）と子ども mB2。
-- 家族 C: 大人 uC1（mC1）と子ども mC2。uN はどの家族にもいない
insert into pg_temp.ids values
  ('fA', 'e0115000-0000-4000-8000-00000000000a'), ('fB', 'e0115000-0000-4000-8000-00000000000b'),
  ('fC', 'e0115000-0000-4000-8000-00000000000c'),
  ('uA1', 'e0115100-0000-4000-8000-0000000000a1'), ('uA2', 'e0115100-0000-4000-8000-0000000000a2'),
  ('uB1', 'e0115100-0000-4000-8000-0000000000b1'), ('uC1', 'e0115100-0000-4000-8000-0000000000c1'),
  ('uN', 'e0115100-0000-4000-8000-0000000000ff'),
  ('mA1', 'e0115200-0000-4000-8000-0000000000a1'), ('mA2', 'e0115200-0000-4000-8000-0000000000a2'),
  ('mA3', 'e0115200-0000-4000-8000-0000000000a3'), ('mB1', 'e0115200-0000-4000-8000-0000000000b1'),
  ('mB2', 'e0115200-0000-4000-8000-0000000000b2'), ('mC1', 'e0115200-0000-4000-8000-0000000000c1'),
  ('mC2', 'e0115200-0000-4000-8000-0000000000c2'),
  ('xNone', 'e0115200-0000-4000-8000-0000000000e1');

insert into auth.users (id, email)
select pg_temp.id(n), 'e011-' || lower(n) || '-' || substr(pg_temp.id(n)::text, 1, 8) || '@example.test'
from unnest(array['uA1', 'uA2', 'uB1', 'uC1', 'uN']) n;

insert into public.families (id, name) values
  (pg_temp.id('fA'), 'E-011 routines A'), (pg_temp.id('fB'), 'E-011 routines B'), (pg_temp.id('fC'), 'E-011 routines C');

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  (pg_temp.id('mA1'), pg_temp.id('fA'), pg_temp.id('uA1'), 'adult A1', 'preset1', 'adult'),
  (pg_temp.id('mA2'), pg_temp.id('fA'), pg_temp.id('uA2'), 'adult A2', 'preset2', 'adult'),
  (pg_temp.id('mA3'), pg_temp.id('fA'), null, 'child A3', 'preset3', 'child'),
  (pg_temp.id('mB1'), pg_temp.id('fB'), pg_temp.id('uB1'), 'adult B1', 'preset4', 'adult'),
  (pg_temp.id('mB2'), pg_temp.id('fB'), null, 'child B2', 'preset5', 'child'),
  (pg_temp.id('mC1'), pg_temp.id('fC'), pg_temp.id('uC1'), 'adult C1', 'preset6', 'adult'),
  (pg_temp.id('mC2'), pg_temp.id('fC'), null, 'child C2', 'preset7', 'child');

-- create_routine / update_routine / reorder_routines / archive_routine を、名前で呼ぶ SQL にする
create function pg_temp.csql(
  p_family text, p_client integer, p_title text, p_icon text, p_rule jsonb, p_assignees text[], p_time text
) returns text language sql as $$
  select format('select public.create_routine(%L, %L, %L, %L, %L, %L, %L)',
    pg_temp.id(p_family), pg_temp.k(p_client), p_title, p_icon, p_rule,
    case when p_assignees is null then null
         else array(select pg_temp.id(x) from unnest(p_assignees) with ordinality t(x, n) order by n) end,
    p_time);
$$;
create function pg_temp.cres(
  p_user text, p_family text, p_client integer, p_title text, p_icon text, p_rule jsonb, p_assignees text[],
  p_time text default null
) returns jsonb language sql as $$
  select pg_temp.run(pg_temp.id(p_user), pg_temp.csql(p_family, p_client, p_title, p_icon, p_rule, p_assignees, p_time));
$$;
create function pg_temp.cerr(
  p_user text, p_family text, p_client integer, p_title text, p_icon text, p_rule jsonb, p_assignees text[],
  p_time text default null
) returns text language sql as $$
  select coalesce(pg_temp.cres(p_user, p_family, p_client, p_title, p_icon, p_rule, p_assignees, p_time) ->> 'error', 'no error');
$$;

-- 規則の短い書き方（start_date は 2026-12-02 固定）
create function pg_temp.rd(p_interval integer default 1) returns jsonb language sql as $$
  select jsonb_build_object('freq', 'daily', 'interval', p_interval, 'start_date', '2026-12-02');
$$;
create function pg_temp.rw(p_weekdays integer[], p_interval integer default 1) returns jsonb language sql as $$
  select jsonb_build_object('freq', 'weekly', 'interval', p_interval, 'weekdays', to_jsonb(p_weekdays), 'start_date', '2026-12-02');
$$;
create function pg_temp.rm(p_day integer, p_interval integer default 1) returns jsonb language sql as $$
  select jsonb_build_object('freq', 'monthly', 'interval', p_interval, 'month_day', p_day, 'start_date', '2026-12-02');
$$;
create function pg_temp.ra() returns jsonb language sql as $$
  select jsonb_build_object('freq', 'anytime', 'interval', 1, 'start_date', '2026-12-02');
$$;

-- クライアント番号から作ったルーティンの id
create function pg_temp.rid(p_n integer) returns uuid language sql stable as $$
  select r.id from public.routines r where r.client_id = pg_temp.k(p_n);
$$;

-- 押印・台帳・家族の状態（全列）。更新・アーカイブが書かないことの確認用
create function pg_temp.core_digest() returns text language sql security definer set search_path = '' as $$
  select md5(concat_ws('#',
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.stamps t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.id), '') from public.energy_ledger t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%')),
    (select coalesce(string_agg(t::text, '|' order by t.family_id), '') from public.family_state t
       where t.family_id in (select i.id from pg_temp.ids i where i.name like 'f%'))
  ));
$$;

-- 押印のある状態を作る（postgres で直接。日付は固定）: ルーティン p_n の担当者それぞれに 2026-12-02 の押印と台帳
create function pg_temp.seed_stamps(p_n integer, p_base integer) returns void language plpgsql as $$
declare
  v_family uuid := (select r.family_id from public.routines r where r.id = pg_temp.rid(p_n));
begin
  insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by, created_at)
  select v_family, a.routine_id, a.member_id, date '2026-12-02', pg_temp.k(p_base + row_number() over (order by a.member_id)::int),
    a.member_id, timestamptz '2026-12-02 10:00+09'
  from public.routine_assignees a where a.routine_id = pg_temp.rid(p_n);
  insert into public.energy_ledger (family_id, amount, reason, ref_id, created_at)
  select s.family_id, 1, 'stamp', s.id, timestamptz '2026-12-02 10:00+09'
  from public.stamps s where s.routine_id = pg_temp.rid(p_n);
  update public.family_state f
  set energy_balance = f.energy_balance + (select count(*) from public.stamps s where s.routine_id = pg_temp.rid(p_n)),
      updated_at = timestamptz '2026-12-02 10:00+09'
  where f.family_id = v_family;
end;
$$;

-- update_routine / reorder_routines / archive_routine を名前で呼ぶ
create function pg_temp.usql(p_routine uuid, p_title text, p_icon text, p_rule jsonb, p_assignees text[], p_time text)
returns text language sql as $$
  select format('select public.update_routine(%L, %L, %L, %L, %L, %L)', p_routine, p_title, p_icon, p_rule,
    case when p_assignees is null then null
         else array(select pg_temp.id(x) from unnest(p_assignees) with ordinality t(x, n) order by n) end,
    p_time);
$$;
create function pg_temp.ures(p_user text, p_routine uuid, p_title text, p_icon text, p_rule jsonb, p_assignees text[], p_time text default null)
returns jsonb language sql as $$
  select pg_temp.run(pg_temp.id(p_user), pg_temp.usql(p_routine, p_title, p_icon, p_rule, p_assignees, p_time));
$$;
create function pg_temp.uerr(p_user text, p_routine uuid, p_title text, p_icon text, p_rule jsonb, p_assignees text[], p_time text default null)
returns text language sql as $$
  select coalesce(pg_temp.ures(p_user, p_routine, p_title, p_icon, p_rule, p_assignees, p_time) ->> 'error', 'no error');
$$;
create function pg_temp.rsql(p_family text, p_freq text, p_ids uuid[]) returns text language sql as $$
  select format('select public.reorder_routines(%L, %L, %L)', pg_temp.id(p_family), p_freq, p_ids);
$$;
create function pg_temp.asql(p_routine uuid) returns text language sql as $$
  select format('select public.archive_routine(%L)', p_routine);
$$;
create function pg_temp.arun(p_user text, p_routine uuid) returns jsonb language sql as $$
  select pg_temp.run(pg_temp.id(p_user), pg_temp.asql(p_routine));
$$;
create function pg_temp.aerr(p_user text, p_routine uuid) returns text language sql as $$
  select coalesce(pg_temp.arun(p_user, p_routine) ->> 'error', 'no error');
$$;

-- ロール付きで SQL を実行し、エラーを返す（DML も）。エラーのときに書かれていたら [WROTE]
create function pg_temp.exec_err(p_role text, p_user uuid, p_sql text) returns text language plpgsql as $$
declare
  v_before text := pg_temp.digest();
  v_err text := 'no error';
  v_state text;
  v_message text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', p_role)::text, true);
  execute format('set local role %I', p_role);
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
    v_err := concat_ws(' ', v_state, v_message);
  end;
  execute 'reset role';
  if v_err <> 'no error' and pg_temp.digest() <> v_before then
    v_err := v_err || ' [WROTE]';
  end if;
  return v_err;
end;
$$;

-- A のルーティン 2 件（client 1・2、担当者あり）と B の 1 件（client 3）
select pg_temp.cres('uA1', 'fA', 1, 'A1', 'sun', pg_temp.rw(array[1]), array['mA1', 'mA3']);
select pg_temp.cres('uA1', 'fA', 2, 'A2', 'sun', pg_temp.rw(array[2]), array['mA2']);
select pg_temp.cres('uB1', 'fB', 3, 'B1', 'star', pg_temp.rd(), array['mB2']);
select is((select count(*) from public.routines where family_id = pg_temp.id('fA')), 2::bigint, 'setup: family A has 2 routines');
select is((select count(*) from public.routine_assignees where family_id = pg_temp.id('fA')), 3::bigint, 'setup: family A has 3 assignee rows');

-- 別家族・家族なしのユーザー: 4 つの RPC は 42501 で何も書かない（別家族のルーティン・メンバーを指定した場合を含む）-----
select is(pg_temp.cerr('uB1', 'fA', 20, 'x', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'create: another family user, family A');
select is(pg_temp.cerr('uN', 'fA', 20, 'x', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'create: a user without a family, family A');
select is(pg_temp.cerr('uB1', 'fB', 20, 'x', 'sun', pg_temp.rd(), array['mB2', 'mA1']), '42501 not_family_member assignee_not_in_family', 'create: own family with an assignee of family A');
select is(pg_temp.cerr('uB1', 'fB', 1, 'A1', 'sun', pg_temp.rw(array[1]), array['mB2']), 'SC003 client_id_conflict', 'create: another family cannot replay a client_id of family A (no replay across families)');
select is(pg_temp.uerr('uB1', pg_temp.rid(1), 'x', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'update: another family user, routine of A');
select is(pg_temp.uerr('uN', pg_temp.rid(1), 'x', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'update: a user without a family, routine of A');
select is(pg_temp.uerr('uB1', pg_temp.rid(3), 'x', 'sun', pg_temp.rd(), array['mB2', 'mA1']), '42501 not_family_member assignee_not_in_family', 'update: own routine with an assignee of family A');
select is(
  pg_temp.run(pg_temp.id('uB1'), format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fA'), 'weekly', array[pg_temp.rid(1), pg_temp.rid(2)])) ->> 'error',
  '42501 not_family_member', 'reorder: another family user, family A');
select is(
  pg_temp.run(pg_temp.id('uN'), format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fA'), 'weekly', array[pg_temp.rid(1), pg_temp.rid(2)])) ->> 'error',
  '42501 not_family_member', 'reorder: a user without a family, family A');
select is(
  pg_temp.run(pg_temp.id('uB1'), format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fB'), 'weekly', array[pg_temp.rid(1), pg_temp.rid(2)])) ->> 'error',
  '42501 not_family_member routine_not_in_family', 'reorder: own family with the routines of family A');
select is(pg_temp.aerr('uB1', pg_temp.rid(1)), '42501 not_family_member', 'archive: another family user, routine of A');
select is(pg_temp.aerr('uN', pg_temp.rid(1)), '42501 not_family_member', 'archive: a user without a family, routine of A');
select is(pg_temp.aerr('uA1', pg_temp.rid(3)), '42501 not_family_member', 'archive: the other way round (A user, routine of B)');
select is((select count(*) from public.routines where archived_at is not null and family_id in (pg_temp.id('fA'), pg_temp.id('fB'))), 0::bigint, 'nothing was archived by the denied calls');

-- anon: EXECUTE が無く 42501 --------------------------------------------------------------------------------
select is(
  pg_temp.exec_err('anon', null, format('select public.create_routine(%L, %L, %L, %L, %L, %L)',
    pg_temp.id('fA'), pg_temp.k(21), 'x', 'sun', pg_temp.rd(), array[pg_temp.id('mA1')])),
  '42501 permission denied for function create_routine', 'anon: create_routine');
select is(
  pg_temp.exec_err('anon', null, format('select public.update_routine(%L, %L, %L, %L, %L)',
    pg_temp.rid(1), 'x', 'sun', pg_temp.rd(), array[pg_temp.id('mA1')])),
  '42501 permission denied for function update_routine', 'anon: update_routine');
select is(
  pg_temp.exec_err('anon', null, format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fA'), 'weekly', array[pg_temp.rid(1), pg_temp.rid(2)])),
  '42501 permission denied for function reorder_routines', 'anon: reorder_routines');
select is(
  pg_temp.exec_err('anon', null, format('select public.archive_routine(%L)', pg_temp.rid(1))),
  '42501 permission denied for function archive_routine', 'anon: archive_routine');

-- EXECUTE の付与（public の関数は authenticated だけ、private の関数は誰にも無い）---------------------------------------
select ok(
  has_function_privilege('authenticated', 'public.create_routine(uuid, uuid, text, text, jsonb, uuid[], text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.update_routine(uuid, text, text, jsonb, uuid[], text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.reorder_routines(uuid, text, uuid[])', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.archive_routine(uuid)', 'EXECUTE'),
  'privileges: authenticated can execute the 4 RPCs'
);
select ok(
  not has_function_privilege('anon', 'public.create_routine(uuid, uuid, text, text, jsonb, uuid[], text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.update_routine(uuid, text, text, jsonb, uuid[], text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.reorder_routines(uuid, text, uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.archive_routine(uuid)', 'EXECUTE'),
  'privileges: anon cannot execute the 4 RPCs'
);
select ok(
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""'])
   from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('create_routine', 'update_routine', 'reorder_routines', 'archive_routine')),
  'privileges: the 4 RPCs are security definer with search_path = ""'
);
select is(
  (select count(*) from pg_proc p
   where p.pronamespace = 'private'::regnamespace
     and p.proname in ('routine_json', 'clean_routine_title', 'check_routine_icon', 'check_time_of_day', 'check_routine_assignees',
                       'normalize_rule', 'is_scheduled', 'rule_json', 'legacy_rule')
     and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('authenticated', p.oid, 'EXECUTE'))),
  0::bigint, 'privileges: the private helper functions have no EXECUTE for anon and authenticated'
);

-- 直接の書き込みは拒否されたまま（自分の家族の行にも、別家族の行にも）----------------------------------------------------
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ insert into public.routines (family_id, title, icon, sort_order, rule) values (%L, 'direct', 'sun', 9, %L) $$,
    pg_temp.id('fA'), pg_temp.rd())), '42501 permission denied for table routines', 'direct: insert into routines (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ update public.routines set title = 'direct' where id = %L $$, pg_temp.rid(1))),
  '42501 permission denied for table routines', 'direct: update of routines (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ update public.routines set archived_at = now() where id = %L $$, pg_temp.rid(3))),
  '42501 permission denied for table routines', 'direct: update of routines (another family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ delete from public.routines where id = %L $$, pg_temp.rid(1))),
  '42501 permission denied for table routines', 'direct: delete from routines (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ insert into public.routine_assignees (family_id, routine_id, member_id) values (%L, %L, %L) $$,
    pg_temp.id('fA'), pg_temp.rid(2), pg_temp.id('mA1'))),
  '42501 permission denied for table routine_assignees', 'direct: insert into routine_assignees (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ update public.routine_assignees set member_id = %L where routine_id = %L $$, pg_temp.id('mA1'), pg_temp.rid(2))),
  '42501 permission denied for table routine_assignees', 'direct: update of routine_assignees (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uA1'),
  format($$ delete from public.routine_assignees where routine_id = %L $$, pg_temp.rid(1))),
  '42501 permission denied for table routine_assignees', 'direct: delete from routine_assignees (own family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uB1'),
  format($$ delete from public.routine_assignees where routine_id = %L $$, pg_temp.rid(1))),
  '42501 permission denied for table routine_assignees', 'direct: delete from routine_assignees (another family)');
select is(pg_temp.exec_err('authenticated', pg_temp.id('uN'),
  format($$ insert into public.routines (family_id, title, icon, sort_order, rule) values (%L, 'direct', 'sun', 9, %L) $$,
    pg_temp.id('fA'), pg_temp.rd())), '42501 permission denied for table routines', 'direct: insert by a user without a family');
select is(pg_temp.exec_err('anon', null,
  format($$ insert into public.routines (family_id, title, icon, sort_order, rule) values (%L, 'direct', 'sun', 9, %L) $$,
    pg_temp.id('fA'), pg_temp.rd())), '42501 permission denied for table routines', 'direct: insert by anon');
select is(pg_temp.exec_err('anon', null, format($$ delete from public.routines where id = %L $$, pg_temp.rid(1))),
  '42501 permission denied for table routines', 'direct: delete by anon');

-- 読み取りは自分の家族だけ（RLS）。別家族・家族なし・anon は 0 行 -------------------------------------------------------
create function pg_temp.count_as(p_role text, p_user uuid, p_sql text) returns bigint language plpgsql as $$
declare
  v_count bigint;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', p_role)::text, true);
  execute format('set local role %I', p_role);
  execute p_sql into v_count;
  execute 'reset role';
  return v_count;
end;
$$;
select is(pg_temp.count_as('authenticated', pg_temp.id('uA1'), 'select count(*) from public.routines'), 2::bigint, 'read: a user of A reads the 2 routines of A only');
select is(pg_temp.count_as('authenticated', pg_temp.id('uA1'), 'select count(*) from public.routine_assignees'), 3::bigint, 'read: a user of A reads the 3 assignee rows of A only');
select is(pg_temp.count_as('authenticated', pg_temp.id('uB1'), 'select count(*) from public.routines'), 1::bigint, 'read: a user of B reads the 1 routine of B only');
select is(pg_temp.count_as('authenticated', pg_temp.id('uN'), 'select count(*) from public.routines'), 0::bigint, 'read: a user without a family reads no routines');
select is(pg_temp.count_as('authenticated', pg_temp.id('uN'), 'select count(*) from public.routine_assignees'), 0::bigint, 'read: a user without a family reads no routine_assignees');
select is(pg_temp.count_as('anon', null, 'select count(*) from public.routines'), 0::bigint, 'read: anon reads no routines');
select is(pg_temp.count_as('anon', null, 'select count(*) from public.routine_assignees'), 0::bigint, 'read: anon reads no routine_assignees');

select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.id('fA'), pg_temp.id('fB'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for every family'
);

select * from finish();
rollback;
