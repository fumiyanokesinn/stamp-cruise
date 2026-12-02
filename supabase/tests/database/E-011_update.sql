-- E-011-be-2: update_routine（D-204 (a) の update_routine・(d)。受入条件 4。F-0823）
-- 押印のある状態で更新し、前後の stamps・energy_ledger・family_state を全列で比べる。エラーのたびに何も書かれていないことも確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(55);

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
  ('fA', 'e0112000-0000-4000-8000-00000000000a'), ('fB', 'e0112000-0000-4000-8000-00000000000b'),
  ('fC', 'e0112000-0000-4000-8000-00000000000c'),
  ('uA1', 'e0112100-0000-4000-8000-0000000000a1'), ('uA2', 'e0112100-0000-4000-8000-0000000000a2'),
  ('uB1', 'e0112100-0000-4000-8000-0000000000b1'), ('uC1', 'e0112100-0000-4000-8000-0000000000c1'),
  ('uN', 'e0112100-0000-4000-8000-0000000000ff'),
  ('mA1', 'e0112200-0000-4000-8000-0000000000a1'), ('mA2', 'e0112200-0000-4000-8000-0000000000a2'),
  ('mA3', 'e0112200-0000-4000-8000-0000000000a3'), ('mB1', 'e0112200-0000-4000-8000-0000000000b1'),
  ('mB2', 'e0112200-0000-4000-8000-0000000000b2'), ('mC1', 'e0112200-0000-4000-8000-0000000000c1'),
  ('mC2', 'e0112200-0000-4000-8000-0000000000c2'),
  ('xNone', 'e0112200-0000-4000-8000-0000000000e1');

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

-- ルーティン: X = 週 月・水 07:30 の 3 人（client 1）、Y = 週 火（2）、D1・D2 = 毎日（3・4）、B の 1 件（6）
select pg_temp.cres('uA1', 'fA', 1, 'X', 'sun', pg_temp.rw(array[1, 3]), array['mA1', 'mA2', 'mA3'], '07:30');
select pg_temp.cres('uA1', 'fA', 2, 'Y', 'sun', pg_temp.rw(array[2]), array['mA1']);
select pg_temp.cres('uA1', 'fA', 3, 'D1', 'sun', pg_temp.rd(), array['mA1']);
select pg_temp.cres('uA1', 'fA', 4, 'D2', 'sun', pg_temp.rd(), array['mA2']);
select pg_temp.cres('uB1', 'fB', 6, 'B', 'star', pg_temp.rd(), array['mB2']);
select pg_temp.seed_stamps(1, 200);

select is((select count(*) from public.stamps where routine_id = pg_temp.rid(1)), 3::bigint, 'setup: X has 3 stamps (one per assignee)');
select is((select energy_balance from public.family_state where family_id = pg_temp.id('fA')), 3, 'setup: energy balance 3');

-- 更新 1: 名前・アイコン・規則・時間帯・担当者をまとめて変える（押印のある状態。前後で 3 テーブルを全列で比べる）----
select set_config('t.core', pg_temp.core_digest(), true);
select set_config('t.u1', pg_temp.ures('uA2', pg_temp.rid(1), E'　新しい X\t', 'moon.stars', pg_temp.rw(array[4, 2], 2), array['mA2'], '21:30')::text, true);
select is(current_setting('t.u1')::jsonb ->> 'outcome', 'updated', 'update: outcome is updated (by the other adult)');
select is(
  (current_setting('t.u1')::jsonb -> 'routine') - 'id' - 'created_at',
  jsonb_build_object(
    'family_id', pg_temp.id('fA'), 'title', '新しい X', 'icon', 'moon.stars',
    'rule', '{"freq":"weekly","interval":2,"weekdays":[2,4],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
    'freq', 'weekly', 'time_of_day', '21:30', 'sort_order', 1, 'archived_at', null::text,
    'assignee_ids', jsonb_build_array(pg_temp.id('mA2'))),
  'update: trimmed title, weekdays ascending, the same sort_order within the same freq, assignees replaced'
);
select results_eq(
  $$ select title, icon, rule ->> 'interval', time_of_day, freq from public.routines where id = pg_temp.rid(1) $$,
  $$ values ('新しい X'::text, 'moon.stars'::text, '2'::text, '21:30'::text, 'weekly'::text) $$,
  'update: the row holds the new values'
);
select results_eq(
  $$ select member_id from public.routine_assignees where routine_id = pg_temp.rid(1) $$,
  format($$ values (%L::uuid) $$, pg_temp.id('mA2')),
  'update: assignees are exactly the given set (mA1 and mA3 are removed)'
);
select is(pg_temp.core_digest(), current_setting('t.core'), 'update: stamps, energy_ledger and family_state are identical in every column before and after');
select is((select count(*) from public.stamps where routine_id = pg_temp.rid(1)), 3::bigint, 'update: the stamps of the removed assignees remain');

-- 同じ値の再送は unchanged（何も書かない）---------------------------------------------------
select set_config('t.all', pg_temp.digest(), true);
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA2'], '21:30') ->> 'outcome',
  'unchanged', 'resend: the same values are unchanged'
);
select is(pg_temp.digest(), current_setting('t.all'), 'resend: nothing is written (all tables identical)');
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA2'], '21:30') -> 'routine',
  current_setting('t.u1')::jsonb -> 'routine', 'resend: returns the same routine'
);
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA2', 'mA1'], '21:30') ->> 'outcome',
  'updated', 'assignees: adding a member is an update');
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA1', 'mA2'], '21:30') ->> 'outcome',
  'unchanged', 'assignees: the same set in another order is unchanged');

-- 時間帯を省くと消える ------------------------------------------------------------------
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA1', 'mA2']) ->> 'outcome',
  'updated', 'time_of_day: omitting it is an update'
);
select ok((select time_of_day is null from public.routines where id = pg_temp.rid(1)), 'time_of_day: omitting it clears the time');
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA1', 'mA2']) ->> 'outcome',
  'unchanged', 'time_of_day: omitted again is unchanged'
);
select is(
  pg_temp.ures('uA1', pg_temp.rid(1), '新しい X', 'moon.stars', pg_temp.rw(array[2, 4], 2), array['mA1', 'mA2'], '00:00') ->> 'outcome',
  'updated', 'time_of_day: 00:00 is a value (not the same as omitted)'
);

-- 更新は後に届いたものが勝つ --------------------------------------------------------------
select pg_temp.ures('uA1', pg_temp.rid(1), '一つ目', 'sun', pg_temp.rd(), array['mA1']);
select pg_temp.ures('uA2', pg_temp.rid(1), '二つ目', 'moon', pg_temp.rd(2), array['mA3']);
select results_eq(
  $$ select r.title, r.icon, r.rule ->> 'interval', (select array_agg(a.member_id) from public.routine_assignees a where a.routine_id = r.id)
     from public.routines r where r.id = pg_temp.rid(1) $$,
  format($$ values ('二つ目'::text, 'moon'::text, '2'::text, array[%L::uuid]) $$, pg_temp.id('mA3')),
  'last write wins: the later update replaces everything'
);

-- freq を変えると新しい区分の最後に並ぶ。元の区分のほかの行は変わらない ---------------------------------
-- いま: 日ごと D1=1・D2=2・X=3（上で daily にした）、週ごと Y=1
select is((select sort_order from public.routines where id = pg_temp.rid(1)), 3, 'freq change: weekly -> daily puts X last in daily');
select is((select sort_order from public.routines where id = pg_temp.rid(2)), 2, 'freq change: Y in weekly keeps its number (X left a gap, no renumbering)');
select pg_temp.ures('uA1', pg_temp.rid(3), 'D1', 'sun', pg_temp.rw(array[5]), array['mA1']);
select results_eq(
  $$ select r.title, r.freq, r.sort_order from public.routines r where r.family_id = pg_temp.id('fA') order by r.freq, r.sort_order $$,
  $$ values ('D2'::text, 'daily'::text, 2), ('二つ目', 'daily', 3), ('Y', 'weekly', 2), ('D1', 'weekly', 3) $$,
  'freq change: D1 daily -> weekly goes after Y; D2 and X keep their numbers (no renumbering)'
);
select is((select sort_order from public.routines where id = pg_temp.rid(6)), 1, 'freq change: another family is not touched');

-- アーカイブ済みは更新できない -----------------------------------------------------------------
update public.routines set archived_at = timestamptz '2026-12-01 09:00+09' where id = pg_temp.rid(4);
select is(pg_temp.uerr('uA1', pg_temp.rid(4), 'D2', 'sun', pg_temp.rd(), array['mA2']), 'SC025 routine_archived', 'archived: an archived routine cannot be updated');
select is(pg_temp.uerr('uA1', pg_temp.rid(4), '', 'Bad', '{}', '{}', '24:00'), 'SC025 routine_archived', 'order: (4) archived comes before (5) value checks');
select is(pg_temp.uerr('uB1', pg_temp.rid(4), 'D2', 'sun', pg_temp.rd(), array['mA2']), '42501 not_family_member', 'order: (2) family check comes before (4) archived');

-- 判定の順と拒否（何も書かない）---------------------------------------------------------------
select is(pg_temp.uerr('uB1', pg_temp.rid(2), null, 'sun', pg_temp.rd(), array['mA1']), '22023 invalid_argument', 'order: (1) null comes before (2) family check');
select is(pg_temp.uerr('uB1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'family: another family routine is 42501');
select is(pg_temp.uerr('uB1', pg_temp.rid(2), '', 'Bad', '{}', '{}', '24:00'), '42501 not_family_member', 'order: (2) family check comes before (5) value checks');
select is(pg_temp.uerr('uA1', pg_temp.id('xNone'), 'Y', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'family: a routine that does not exist is 42501');
select is(pg_temp.uerr('uN', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1']), '42501 not_family_member', 'family: a user without a family is 42501');
select is(pg_temp.uerr('uA1', null, 'Y', 'sun', pg_temp.rd(), array['mA1']), '22023 invalid_argument', 'null: p_routine_id');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', null, pg_temp.rd(), array['mA1']), '22023 invalid_argument', 'null: p_icon');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', null, array['mA1']), '22023 invalid_argument', 'null: p_rule');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), null), '22023 invalid_argument', 'null: p_assignee_ids');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1', 'NULL']), '22023 invalid_argument', 'null: an element of p_assignee_ids');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), '', '', '{}', '{}', '24:00'), 'SC020 invalid_routine title', 'order: (5) title comes before icon, rule, time');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'Bad', '{}', '{}', '24:00'), 'SC020 invalid_routine icon', 'order: (5) icon comes before rule');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', '{"freq":"daily","interval":1}', '{}', '24:00'), 'SC021 invalid_rule start_date', 'order: (5) rule comes before time_of_day');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), '{}', '24:00'), 'SC022 invalid_time_of_day time_of_day', 'order: (5) time_of_day comes before (6) assignees');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), '', 'sun', pg_temp.rd(), array['mB2']), 'SC020 invalid_routine title', 'order: (5) value checks come before (6) a foreign assignee');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), repeat('a', 21), 'sun', pg_temp.rd(), array['mA1']), 'SC020 invalid_routine title', 'title: 21 characters');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), E'　\t ', 'sun', pg_temp.rd(), array['mA1']), 'SC020 invalid_routine title', 'title: only spaces');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', repeat('a', 65), pg_temp.rd(), array['mA1']), 'SC020 invalid_routine icon', 'icon: 65 characters');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'a b', pg_temp.rd(), array['mA1']), 'SC020 invalid_routine icon', 'icon: space');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd() || '{"extra": 1}', array['mA1']), 'SC021 invalid_rule rule', 'rule: unknown key');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rw(array[8]), array['mA1']), 'SC021 invalid_rule weekdays', 'rule: weekday 8');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1'], '24:00'), 'SC022 invalid_time_of_day time_of_day', 'time_of_day: 24:00');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1'], '12:30:00'), 'SC022 invalid_time_of_day time_of_day', 'time_of_day: with seconds');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), '{}'), 'SC023 invalid_assignees empty', 'assignees: none');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1', 'mA1']), 'SC023 invalid_assignees duplicate', 'assignees: duplicate');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1', 'mB2']), '42501 not_family_member assignee_not_in_family', 'assignees: a member of another family');
select is(pg_temp.uerr('uA1', pg_temp.rid(2), 'Y', 'sun', pg_temp.rd(), array['mA1', 'xNone']), '42501 not_family_member assignee_not_in_family', 'assignees: a member that does not exist');

-- 境界の内側は通る ---------------------------------------------------------------------------
select is(
  pg_temp.ures('uA1', pg_temp.rid(2), repeat('あ', 20), repeat('a', 64), pg_temp.rd(99), array['mA1', 'mA2', 'mA3'], '23:59') ->> 'outcome',
  'updated', 'boundary: 20-character title, 64-character icon, interval 99, time 23:59'
);

-- 押印のある状態で、規則を変えても担当者を外しても押印・台帳・残高は変わらない -------------------------------
select set_config('t.core', pg_temp.core_digest(), true);
select pg_temp.ures('uA1', pg_temp.rid(1), 'X', 'sun', pg_temp.rm(15, 3), array['mA3']);
select pg_temp.ures('uA1', pg_temp.rid(1), 'X', 'sun', pg_temp.ra(), array['mA1', 'mA2']);
select is(pg_temp.core_digest(), current_setting('t.core'), 'stamps: two more edits (rule and assignees) leave stamps, energy_ledger and family_state identical');
select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.id('fA'), pg_temp.id('fB'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for every family'
);

select * from finish();
rollback;
