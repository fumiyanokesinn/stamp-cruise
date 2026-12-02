-- E-011-be-2: create_routine（D-204 (a) の create_routine・(d)。受入条件 1・2。F-0801・F-0821）
-- 規則の検査そのものは E-011_rule.sql（E-011-be-1）。ここでは RPC から SC021 が出て何も書かれないことと、time_of_day の SC022 を確かめる
-- エラーのたびに、何も書かれていないこと（pg_temp.run が [WROTE] を付ける）も確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(85);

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
  ('fA', 'e0111000-0000-4000-8000-00000000000a'), ('fB', 'e0111000-0000-4000-8000-00000000000b'),
  ('fC', 'e0111000-0000-4000-8000-00000000000c'),
  ('uA1', 'e0111100-0000-4000-8000-0000000000a1'), ('uA2', 'e0111100-0000-4000-8000-0000000000a2'),
  ('uB1', 'e0111100-0000-4000-8000-0000000000b1'), ('uC1', 'e0111100-0000-4000-8000-0000000000c1'),
  ('uN', 'e0111100-0000-4000-8000-0000000000ff'),
  ('mA1', 'e0111200-0000-4000-8000-0000000000a1'), ('mA2', 'e0111200-0000-4000-8000-0000000000a2'),
  ('mA3', 'e0111200-0000-4000-8000-0000000000a3'), ('mB1', 'e0111200-0000-4000-8000-0000000000b1'),
  ('mB2', 'e0111200-0000-4000-8000-0000000000b2'), ('mC1', 'e0111200-0000-4000-8000-0000000000c1'),
  ('mC2', 'e0111200-0000-4000-8000-0000000000c2'),
  ('xNone', 'e0111200-0000-4000-8000-0000000000e1');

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

-- 以降の定数: 規則の例
-- 作成 1: 名前の前後の空白を除き、曜日は昇順、担当者はメンバーの固定順で返る -----------------
select set_config('t.r1', pg_temp.cres('uA1', 'fA', 1, E'　 朝の支度\t', 'sun.max',
  '{"freq":"weekly","interval":1,"weekdays":[5,1,3],"start_date":"2026-12-02"}', array['mA3', 'mA1'], '07:30')::text, true);

select is(current_setting('t.r1')::jsonb ->> 'outcome', 'created', 'create: outcome is created');
select is(
  (current_setting('t.r1')::jsonb -> 'routine') - 'id' - 'created_at',
  jsonb_build_object(
    'family_id', pg_temp.id('fA'), 'title', '朝の支度', 'icon', 'sun.max',
    'rule', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
    'freq', 'weekly', 'time_of_day', '07:30', 'sort_order', 1, 'archived_at', null::text,
    'assignee_ids', jsonb_build_array(pg_temp.id('mA1'), pg_temp.id('mA3'))),
  'create: the routine is trimmed, weekdays ascending, assignees in the fixed member order'
);
select results_eq(
  $$ select family_id, title, icon, freq, time_of_day, sort_order, archived_at is null, client_id, create_request
     from public.routines where id = (current_setting('t.r1')::jsonb #>> '{routine,id}')::uuid $$,
  format($$ values (%L::uuid, '朝の支度'::text, 'sun.max'::text, 'weekly'::text, '07:30'::text, 1, true, %L::uuid, %L::jsonb) $$,
    pg_temp.id('fA'), pg_temp.k(1), jsonb_build_object(
      'family_id', pg_temp.id('fA'), 'title', '朝の支度', 'icon', 'sun.max',
      'rule', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
      'time_of_day', '07:30', 'assignee_ids', jsonb_build_array(pg_temp.id('mA1'), pg_temp.id('mA3')))),
  'create: the row holds the values, the client_id and the request that was sent first'
);
select results_eq(
  $$ select member_id from public.routine_assignees
     where routine_id = (current_setting('t.r1')::jsonb #>> '{routine,id}')::uuid order by member_id $$,
  format($$ values (%L::uuid), (%L::uuid) $$, pg_temp.id('mA1'), pg_temp.id('mA3')),
  'create: one routine_assignees row per assignee (adult and child)'
);
select is(
  (select count(*) from public.routine_assignees where family_id = pg_temp.id('fA')), 2::bigint,
  'create: no other routine_assignees rows'
);

-- 作成 2: 並びは同じ freq の未アーカイブの最後。time_of_day を省くと null -------------------
select set_config('t.r2', pg_temp.cres('uA1', 'fA', 2, 'ごはん', 'fork.knife',
  '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'])::text, true);
select is((current_setting('t.r2')::jsonb #>> '{routine,sort_order}')::int, 1, 'sort: the first daily is 1 (the weekly does not count)');

select set_config('t.r3', pg_temp.run(pg_temp.id('uA2'), format(
  'select public.create_routine(%L, %L, %L, %L, %L, %L)', pg_temp.id('fA'), pg_temp.k(3), 'おふろ', 'drop',
  '{"freq":"weekly","interval":2,"weekdays":[2],"start_date":"2026-12-01"}'::jsonb, array[pg_temp.id('mA2')]))::text, true);
select is(current_setting('t.r3')::jsonb ->> 'outcome', 'created', 'omitted time: created by the other adult with 6 arguments');
select ok(current_setting('t.r3')::jsonb #>> '{routine,time_of_day}' is null, 'omitted time: time_of_day is null');
select is((current_setting('t.r3')::jsonb #>> '{routine,sort_order}')::int, 2, 'sort: the second weekly is 2');

update public.routines set archived_at = now() where client_id = pg_temp.k(3);
select is(
  (pg_temp.cres('uA1', 'fA', 4, 'そうじ', 'trash', '{"freq":"weekly","interval":1,"weekdays":[6],"start_date":"2026-12-02"}',
    array['mA3']) #>> '{routine,sort_order}')::int,
  2, 'sort: after the last weekly is archived the next weekly is 2 (archived rows do not count)'
);
select is(
  (pg_temp.cres('uB1', 'fB', 5, 'B のやること', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}',
    array['mB2']) #>> '{routine,sort_order}')::int,
  1, 'sort: another family starts from 1'
);

-- 再送: 同じ client_id・同じ内容（整えた後の値）----------------------------------------
select set_config('t.n_a', (select count(*) from public.routines where family_id = pg_temp.id('fA'))::text, true);
select set_config('t.rp', pg_temp.cres('uA1', 'fA', 1, E'　 朝の支度\t', 'sun.max',
  '{"freq":"weekly","interval":1,"weekdays":[5,1,3],"start_date":"2026-12-02"}', array['mA3', 'mA1'], '07:30')::text, true);
select is(current_setting('t.rp')::jsonb ->> 'outcome', 'replayed', 'replay: same arguments are replayed');
select is(current_setting('t.rp')::jsonb -> 'routine', current_setting('t.r1')::jsonb -> 'routine', 'replay: returns the first routine');
select is((select count(*) from public.routines where family_id = pg_temp.id('fA'))::text, current_setting('t.n_a'), 'replay: no row is added');
select set_config('t.rp', pg_temp.cres('uA2', 'fA', 1, '朝の支度', 'sun.max',
  '{"freq":"weekly","interval":1,"weekdays":[3,1,5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}',
  array['mA1', 'mA3'], '07:30')::text, true);
select is(current_setting('t.rp')::jsonb ->> 'outcome', 'replayed', 'replay: trimmed title, reordered assignees, 10-key rule from the other adult are the same request');
select is(current_setting('t.rp')::jsonb #>> '{routine,id}', current_setting('t.r1')::jsonb #>> '{routine,id}', 'replay: the same routine id');

-- 再送: 後で編集・アーカイブされても replayed（今の行を返す）-----------------------------
select is(
  pg_temp.run(pg_temp.id('uA1'), format('select public.update_routine(%L, %L, %L, %L, %L, %L)',
    current_setting('t.r1')::jsonb #>> '{routine,id}', '編集後', 'moon',
    '{"freq":"daily","interval":1,"start_date":"2026-12-03"}'::jsonb, array[pg_temp.id('mA2')], '08:00')) ->> 'outcome',
  'updated', 'edited: the routine is updated'
);
select set_config('t.rp', pg_temp.cres('uA1', 'fA', 1, '朝の支度', 'sun.max',
  '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:30')::text, true);
select is(current_setting('t.rp')::jsonb ->> 'outcome', 'replayed', 'replay after an edit: replayed');
select is(current_setting('t.rp')::jsonb #>> '{routine,title}', '編集後', 'replay after an edit: returns the current row, not the first values');
select is(current_setting('t.rp')::jsonb #>> '{routine,freq}', 'daily', 'replay after an edit: the current freq');
select is(
  pg_temp.run(pg_temp.id('uA1'), format('select public.archive_routine(%L)', current_setting('t.r1')::jsonb #>> '{routine,id}')) ->> 'outcome',
  'archived', 'archived: the routine is archived'
);
select set_config('t.rp', pg_temp.cres('uA1', 'fA', 1, '朝の支度', 'sun.max',
  '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:30')::text, true);
select is(current_setting('t.rp')::jsonb ->> 'outcome', 'replayed', 'replay after archive: replayed');
select ok(current_setting('t.rp')::jsonb #>> '{routine,archived_at}' is not null, 'replay after archive: returns the archived row');
select is((select count(*) from public.routines where family_id = pg_temp.id('fA'))::text, current_setting('t.n_a'), 'replay after edit and archive: no row is added');

-- 同じ client_id で別の内容 / 別の家族は SC003（何も書かない）-------------------------------
select is(pg_temp.cerr('uA1', 'fA', 1, '別の名前', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:30'),
  'SC003 client_id_conflict', 'conflict: different title');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:30'),
  'SC003 client_id_conflict', 'conflict: different icon');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":2,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:30'),
  'SC003 client_id_conflict', 'conflict: different rule (interval)');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-03"}', array['mA1', 'mA3'], '07:30'),
  'SC003 client_id_conflict', 'conflict: different rule (start_date)');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], '07:31'),
  'SC003 client_id_conflict', 'conflict: different time_of_day');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA3'], null),
  'SC003 client_id_conflict', 'conflict: time_of_day omitted');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1'], '07:30'),
  'SC003 client_id_conflict', 'conflict: fewer assignees');
select is(pg_temp.cerr('uA1', 'fA', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mA1', 'mA2', 'mA3'], '07:30'),
  'SC003 client_id_conflict', 'conflict: more assignees');
select is(pg_temp.cerr('uB1', 'fB', 1, '朝の支度', 'sun.max', '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"start_date":"2026-12-02"}', array['mB2'], '07:30'),
  'SC003 client_id_conflict', 'conflict: another family using the same client_id');

-- 判定の順（契約 (a) create_routine の (1)〜(7)）---------------------------------------
select is(pg_temp.cerr('uB1', 'fA', 90, null, 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '22023 invalid_argument', 'order: (1) null argument comes before (2) family check');
select is(pg_temp.cerr('uB1', 'fA', 90, '', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '42501 not_family_member', 'order: (2) family check comes before (4) value checks');
select is(pg_temp.cerr('uN', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '42501 not_family_member', 'order: a user without any family gets 42501');
select is(pg_temp.cerr('uA1', null, 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '22023 invalid_argument', 'null: p_family_id');
select is(pg_temp.cerr('uA1', 'fA', null, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '22023 invalid_argument', 'null: p_client_id');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', null, '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  '22023 invalid_argument', 'null: p_icon');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', null, array['mA1']),
  '22023 invalid_argument', 'null: p_rule');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', null),
  '22023 invalid_argument', 'null: p_assignee_ids');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1', 'NULL']),
  '22023 invalid_argument', 'null: an element of p_assignee_ids');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', 'null'::jsonb, array['mA1']),
  'SC021 invalid_rule rule', 'a JSON null rule is not a null argument: SC021 detail rule');
select is(pg_temp.cerr('uA1', 'fA', 90, '', '', '{}', '{}', '24:00'),
  'SC020 invalid_routine title', 'order: (4) title comes before icon, rule, time and assignees');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'Bad Icon', '{}', '{}', '24:00'),
  'SC020 invalid_routine icon', 'order: (4) icon comes before rule');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1}', '{}', '24:00'),
  'SC021 invalid_rule start_date', 'order: (4) rule comes before time_of_day');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', '{}', '24:00'),
  'SC022 invalid_time_of_day time_of_day', 'order: (4) time_of_day comes before (5) assignees');
select is(pg_temp.cerr('uA1', 'fA', 1, '別の名前', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', '{}'),
  'SC023 invalid_assignees empty', 'order: (5) assignees come before (6) the client_id conflict');
select is(pg_temp.cerr('uA1', 'fA', 1, '別の名前', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mB2']),
  '42501 not_family_member assignee_not_in_family', 'order: (5) a foreign assignee comes before (6) the client_id conflict');

-- 値の拒否（何も書かない）-----------------------------------------------------------------
select is(pg_temp.cerr('uA1', 'fA', 90, '', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine title', 'title: empty');
select is(pg_temp.cerr('uA1', 'fA', 90, E'　 \t\n ', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine title', 'title: only spaces, tab and newline (half and full width)');
select is(pg_temp.cerr('uA1', 'fA', 90, repeat('a', 21), 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine title', 'title: 21 characters');
select is(pg_temp.cerr('uA1', 'fA', 90, repeat('あ', 21), 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine title', 'title: 21 full-width characters');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', '', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine icon', 'icon: empty');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'Sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine icon', 'icon: upper case');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'a b', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine icon', 'icon: space');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'a-b', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine icon', 'icon: hyphen');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', repeat('a', 65), '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC020 invalid_routine icon', 'icon: 65 characters');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02","color":"red"}', array['mA1']),
  'SC021 invalid_rule rule', 'rule: unknown key (detail rule, from private.normalize_rule)');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1}', array['mA1']),
  'SC021 invalid_rule start_date', 'rule: start_date missing (detail start_date)');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"weekly","interval":1,"start_date":"2026-12-02"}', array['mA1']),
  'SC021 invalid_rule weekdays', 'rule: weekly without weekdays (detail weekdays)');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'], '24:00'),
  'SC022 invalid_time_of_day time_of_day', 'time_of_day: 24:00');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'], '12:60'),
  'SC022 invalid_time_of_day time_of_day', 'time_of_day: 12:60');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'], '12:30:00'),
  'SC022 invalid_time_of_day time_of_day', 'time_of_day: with seconds');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'], '7:30'),
  'SC022 invalid_time_of_day time_of_day', 'time_of_day: one-digit hour');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1'], ''),
  'SC022 invalid_time_of_day time_of_day', 'time_of_day: empty string');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', '{}'),
  'SC023 invalid_assignees empty', 'assignees: none');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1', 'mA1']),
  'SC023 invalid_assignees duplicate', 'assignees: duplicate');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1', 'mB2']),
  '42501 not_family_member assignee_not_in_family', 'assignees: a member of another family');
select is(pg_temp.cerr('uA1', 'fA', 90, 'やること', 'sun', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mA1', 'xNone']),
  '42501 not_family_member assignee_not_in_family', 'assignees: a member id that does not exist');

-- 境界の内側は通る -----------------------------------------------------------------------
select is(pg_temp.cres('uA1', 'fA', 91, E'　' || repeat('あ', 20) || E'\t', 'a.b0', '{"freq":"daily","interval":99,"start_date":"2026-12-02"}',
  array['mA1'], '00:00') ->> 'outcome', 'created', 'boundary: 20-character title with spaces, time 00:00');
select is(pg_temp.cres('uA1', 'fA', 92, 'やること', repeat('a', 64), '{"freq":"daily","interval":1,"start_date":"2026-12-02"}',
  array['mA1', 'mA2', 'mA3'], '23:59') ->> 'outcome', 'created', 'boundary: 64-character icon, time 23:59, three assignees');
select is(
  (select title from public.routines where client_id = pg_temp.k(91)), repeat('あ', 20), 'boundary: the stored title is trimmed'
);

-- 50 件の上限（家族 C）---------------------------------------------------------------------
-- 未アーカイブ 49 件: 作成 1 + 直接 47 + 終わったやること 1（数える）。ほかにアーカイブ済み 1 件（数えない）
select pg_temp.cres('uC1', 'fC', 100, '最初', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC1']);
insert into public.routines (family_id, title, icon, sort_order, rule)
select pg_temp.id('fC'), 'filler ' || n, 'star', n + 1,
  private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-02', null, null)
from generate_series(1, 47) n;
insert into public.routines (family_id, title, icon, sort_order, rule) values
  (pg_temp.id('fC'), 'ended', 'star', 99,
   private.rule_json('daily', 1, null, null, null, null, null, date '2000-01-01', date '2000-01-02', null));
insert into public.routines (family_id, title, icon, sort_order, rule, archived_at) values
  (pg_temp.id('fC'), 'archived', 'star', 100,
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-02', null, null), now());
select is(
  (select count(*) from public.routines where family_id = pg_temp.id('fC') and archived_at is null), 49::bigint,
  'limit: setup has 49 unarchived routines (an ended one counts, an archived one does not)'
);
select is(
  pg_temp.cres('uC1', 'fC', 101, '50 件目', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC2']) ->> 'outcome',
  'created', 'limit: the 50th routine is created');
select is(
  (select count(*) from public.routines where family_id = pg_temp.id('fC') and archived_at is null), 50::bigint,
  'limit: the family has 50 unarchived routines'
);
select is(
  pg_temp.cerr('uC1', 'fC', 102, '51 件目', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC2']),
  'SC024 routine_limit', 'limit: the 51st routine is SC024 and nothing is written'
);
select is(
  pg_temp.cres('uC1', 'fC', 100, '最初', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC1']) ->> 'outcome',
  'replayed', 'limit: a replay of the first request at 50 routines is replayed (the replay check is before the limit)'
);
select is(
  pg_temp.cres('uC1', 'fC', 101, '50 件目', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC2']) ->> 'outcome',
  'replayed', 'limit: a replay of the 50th request at 50 routines is replayed'
);
select is(
  pg_temp.cerr('uC1', 'fC', 100, '別の名前', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC1']),
  'SC003 client_id_conflict', 'order: (6) the client_id conflict comes before (7) the limit'
);
select is(
  (select count(*) from public.routines where family_id = pg_temp.id('fC') and archived_at is null), 50::bigint,
  'limit: still 50 unarchived routines'
);
select is(
  pg_temp.run(pg_temp.id('uC1'), format('select public.archive_routine(%L)',
    (select id from public.routines where client_id = pg_temp.k(101))::text)) ->> 'outcome',
  'archived', 'limit: archive one routine'
);
select is(
  pg_temp.cres('uC1', 'fC', 102, '51 件目', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC2']) ->> 'outcome',
  'created', 'limit: after an archive there is room again'
);
select is(
  pg_temp.cres('uC1', 'fC', 101, '50 件目', 'star', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mC2']) ->> 'outcome',
  'replayed', 'limit: a replay of an archived routine (at 50 routines again) is replayed'
);

-- 台帳と残高（家族ごとに sum(amount) = energy_balance）------------------------------------
select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.id('fA'), pg_temp.id('fB'), pg_temp.id('fC'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for every family'
);

select * from finish();
rollback;
