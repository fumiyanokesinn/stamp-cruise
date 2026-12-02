-- E-011-be-2: reorder_routines（D-204 (a) の reorder_routines・(d)。受入条件 5。F-0804）
-- エラーのたびに何も書かれていないこと（pg_temp.run が [WROTE] を付ける）も確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(47);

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
  ('fA', 'e0113000-0000-4000-8000-00000000000a'), ('fB', 'e0113000-0000-4000-8000-00000000000b'),
  ('fC', 'e0113000-0000-4000-8000-00000000000c'),
  ('uA1', 'e0113100-0000-4000-8000-0000000000a1'), ('uA2', 'e0113100-0000-4000-8000-0000000000a2'),
  ('uB1', 'e0113100-0000-4000-8000-0000000000b1'), ('uC1', 'e0113100-0000-4000-8000-0000000000c1'),
  ('uN', 'e0113100-0000-4000-8000-0000000000ff'),
  ('mA1', 'e0113200-0000-4000-8000-0000000000a1'), ('mA2', 'e0113200-0000-4000-8000-0000000000a2'),
  ('mA3', 'e0113200-0000-4000-8000-0000000000a3'), ('mB1', 'e0113200-0000-4000-8000-0000000000b1'),
  ('mB2', 'e0113200-0000-4000-8000-0000000000b2'), ('mC1', 'e0113200-0000-4000-8000-0000000000c1'),
  ('mC2', 'e0113200-0000-4000-8000-0000000000c2'),
  ('xNone', 'e0113200-0000-4000-8000-0000000000e1');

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

-- 並び替えの呼び出し。ids は 'cN'（client N のルーティン）・'xNone'・'NULL'
create function pg_temp.rrun(p_user text, p_family text, p_freq text, p_ids text[]) returns jsonb language sql as $$
  select pg_temp.run(pg_temp.id(p_user), format('select public.reorder_routines(%L, %L, %L)',
    pg_temp.id(p_family), p_freq,
    case when p_ids is null then null
         else array(select case when x like 'c%' then pg_temp.rid(substr(x, 2)::integer) else pg_temp.id(x) end
                    from unnest(p_ids) with ordinality t(x, n) order by n) end));
$$;
create function pg_temp.rerr(p_user text, p_family text, p_freq text, p_ids text[]) returns text language sql as $$
  select coalesce(pg_temp.rrun(p_user, p_family, p_freq, p_ids) ->> 'error', 'no error');
$$;
-- 家族 A の並び（区分ごと）
create function pg_temp.order_of(p_freq text) returns text language sql as $$
  select coalesce(string_agg(r.title || '=' || r.sort_order, ',' order by r.sort_order, r.id), '')
  from public.routines r where r.family_id = pg_temp.id('fA') and r.freq = p_freq and r.archived_at is null;
$$;

-- 週 W1〜W3（client 1〜3）、日 D1・D2（4・5）、月 M1（6）、いつでも N1（7）、B の日 B1（8）、週 W4（9、アーカイブ済み）
select pg_temp.cres('uA1', 'fA', 1, 'W1', 'sun', pg_temp.rw(array[1]), array['mA1']);
select pg_temp.cres('uA1', 'fA', 2, 'W2', 'sun', pg_temp.rw(array[2]), array['mA1']);
select pg_temp.cres('uA1', 'fA', 3, 'W3', 'sun', pg_temp.rw(array[3]), array['mA1']);
select pg_temp.cres('uA1', 'fA', 4, 'D1', 'sun', pg_temp.rd(), array['mA1']);
select pg_temp.cres('uA1', 'fA', 5, 'D2', 'sun', pg_temp.rd(), array['mA2']);
select pg_temp.cres('uA1', 'fA', 6, 'M1', 'sun', pg_temp.rm(5), array['mA3']);
select pg_temp.cres('uA1', 'fA', 7, 'N1', 'sun', pg_temp.ra(), array['mA3']);
select pg_temp.cres('uB1', 'fB', 8, 'B1', 'star', pg_temp.rd(), array['mB2']);
select pg_temp.cres('uA1', 'fA', 9, 'W4', 'sun', pg_temp.rw(array[4]), array['mA1']);
update public.routines set archived_at = timestamptz '2026-12-01 09:00+09' where id = pg_temp.rid(9);

select is(pg_temp.order_of('weekly'), 'W1=1,W2=2,W3=3', 'setup: weekly is W1, W2, W3 (W4 is archived)');

-- 並び替え: 区分の全 id を新しい順で渡す。ほかの区分・ほかの家族は変わらない --------------------------------
select set_config('t.others', (select string_agg(r.id || ':' || r.sort_order, ',' order by r.id) from public.routines r
  where not (r.family_id = pg_temp.id('fA') and r.freq = 'weekly' and r.archived_at is null)), true);
select set_config('t.r1', pg_temp.rrun('uA2', 'fA', 'weekly', array['c3', 'c1', 'c2'])::text, true);
select is(current_setting('t.r1')::jsonb ->> 'outcome', 'reordered', 'reorder: outcome is reordered (by the other adult)');
select is(
  current_setting('t.r1')::jsonb - 'outcome',
  jsonb_build_object('freq', 'weekly', 'routine_ids', jsonb_build_array(pg_temp.rid(3), pg_temp.rid(1), pg_temp.rid(2))),
  'reorder: returns the freq and the ids in the new order'
);
select is(pg_temp.order_of('weekly'), 'W3=1,W1=2,W2=3', 'reorder: sort_order is numbered from 1 in the given order');
select is(
  (select string_agg(r.id || ':' || r.sort_order, ',' order by r.id) from public.routines r
   where not (r.family_id = pg_temp.id('fA') and r.freq = 'weekly' and r.archived_at is null)),
  current_setting('t.others'), 'reorder: the other freqs, the archived routine and the other family keep their sort_order'
);
select is(pg_temp.order_of('daily') || ' ' || pg_temp.order_of('monthly') || ' ' || pg_temp.order_of('anytime'), 'D1=1,D2=2 M1=1 N1=1', 'reorder: the other groups are as before');

-- 同じ一覧の再送は同じ結果（何も書かない）-------------------------------------------------------------
select set_config('t.all', pg_temp.digest(), true);
select is(pg_temp.rrun('uA1', 'fA', 'weekly', array['c3', 'c1', 'c2']) ->> 'outcome', 'unchanged', 'resend: the same list is unchanged');
select is(pg_temp.digest(), current_setting('t.all'), 'resend: nothing is written');
select is(
  pg_temp.rrun('uA1', 'fA', 'weekly', array['c3', 'c1', 'c2']) - 'outcome', current_setting('t.r1')::jsonb - 'outcome',
  'resend: the same freq and routine_ids');

-- 1 件の区分・空の区分 ---------------------------------------------------------------------------------
select is(pg_temp.rrun('uA1', 'fA', 'monthly', array['c6']) ->> 'outcome', 'unchanged', 'single: a group of one routine is unchanged');
select is(pg_temp.rrun('uA1', 'fA', 'yearly', '{}') ->> 'outcome', 'unchanged', 'empty: an empty group with an empty list is unchanged');
select is(pg_temp.rrun('uA1', 'fA', 'once', '{}') ->> 'outcome', 'unchanged', 'empty: every one of the 6 freqs is accepted (once)');
select is(pg_temp.rrun('uA1', 'fA', 'daily', array['c5', 'c4']) ->> 'outcome', 'reordered', 'reorder: daily can be reordered');
select is(pg_temp.order_of('daily'), 'D2=1,D1=2', 'reorder: daily is D2, D1');
select is(pg_temp.rrun('uA1', 'fA', 'anytime', array['c7']) ->> 'outcome', 'unchanged', 'single: anytime');

-- 新しい作成は区分の最後。アーカイブした行は対象外 ------------------------------------------------------
select pg_temp.cres('uA1', 'fA', 10, 'W5', 'sun', pg_temp.rw(array[5]), array['mA1']);
select is(pg_temp.order_of('weekly'), 'W3=1,W1=2,W2=3,W5=4', 'create after reorder: the new weekly goes last');
update public.routines set archived_at = timestamptz '2026-12-01 09:00+09' where id = pg_temp.rid(1);
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c3', 'c1', 'c2', 'c10']), 'SC026 stale_order', 'archived: an archived routine in the list is SC026');
select is(pg_temp.rrun('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2']) ->> 'outcome', 'reordered', 'archived: the list without the archived routine is reordered');
select is(pg_temp.order_of('weekly'), 'W5=1,W3=2,W2=3', 'archived: the remaining weekly are numbered from 1');
select is((select sort_order from public.routines where id = pg_temp.rid(1)), 2, 'archived: the archived routine keeps its sort_order');
select is(pg_temp.rrun('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2']) ->> 'outcome', 'unchanged', 'archived: resend is unchanged');

-- SC026（何も書かない）----------------------------------------------------------------------------------
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3']), 'SC026 stale_order', 'stale: one id missing');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2', 'c4']), 'SC026 stale_order', 'stale: an id of another freq (daily) is included');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'c3']), 'SC026 stale_order', 'stale: duplicate id (same length as the group)');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2', 'c2']), 'SC026 stale_order', 'stale: duplicate id (longer than the group)');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', '{}'), 'SC026 stale_order', 'stale: an empty list for a group that has routines');
select is(pg_temp.rerr('uA1', 'fA', 'daily', array['c3', 'c2', 'c5']), 'SC026 stale_order', 'stale: a list of weekly routines passed as daily');
select is(pg_temp.rerr('uA1', 'fA', 'yearly', array['c5']), 'SC026 stale_order', 'stale: a routine of another freq for an empty group');

-- 42501: この家族に無い id は在るかどうかを教えない -----------------------------------------------------------
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2', 'c8']), '42501 not_family_member routine_not_in_family', 'foreign: a routine of another family');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'c2', 'xNone']), '42501 not_family_member routine_not_in_family', 'foreign: an id that does not exist (same error)');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c8']), '42501 not_family_member routine_not_in_family', 'order: (5) a foreign id comes before (6) the stale check');
select is(pg_temp.rerr('uB1', 'fB', 'daily', array['c4']), '42501 not_family_member routine_not_in_family', 'foreign: the other family cannot name a routine of A');
select is(pg_temp.rerr('uB1', 'fA', 'weekly', array['c10', 'c3', 'c2']), '42501 not_family_member', 'family: a user of another family is 42501');
select is(pg_temp.rerr('uN', 'fA', 'weekly', array['c10', 'c3', 'c2']), '42501 not_family_member', 'family: a user without a family is 42501');
select is(pg_temp.rerr('uA1', 'xNone', 'weekly', array['c10', 'c3', 'c2']), '42501 not_family_member', 'family: a family that does not exist is 42501');

-- SC021 freq と判定の順 ------------------------------------------------------------------------------
select is(pg_temp.rerr('uA1', 'fA', 'hourly', array['c10', 'c3', 'c2']), 'SC021 invalid_rule freq', 'freq: not one of the 6');
select is(pg_temp.rerr('uA1', 'fA', '', '{}'), 'SC021 invalid_rule freq', 'freq: empty string');
select is(pg_temp.rerr('uA1', 'fA', 'Weekly', array['c10', 'c3', 'c2']), 'SC021 invalid_rule freq', 'freq: case matters');
select is(pg_temp.rerr('uA1', 'fA', 'hourly', array['c8']), 'SC021 invalid_rule freq', 'order: (4) freq comes before (5) a foreign id');
select is(pg_temp.rerr('uB1', 'fA', 'hourly', array['c5']), '42501 not_family_member', 'order: (2) family check comes before (4) freq');

-- 22023 ---------------------------------------------------------------------------------------------
select is(pg_temp.rerr('uA1', null, 'weekly', array['c10', 'c3', 'c2']), '22023 invalid_argument', 'null: p_family_id');
select is(pg_temp.rerr('uA1', 'fA', null, array['c10', 'c3', 'c2']), '22023 invalid_argument', 'null: p_freq');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', null), '22023 invalid_argument', 'null: p_routine_ids');
select is(pg_temp.rerr('uA1', 'fA', 'weekly', array['c10', 'c3', 'NULL']), '22023 invalid_argument', 'null: an element of p_routine_ids');
select is(pg_temp.rerr('uB1', 'fA', null, array['c10', 'c3', 'c2']), '22023 invalid_argument', 'order: (1) null comes before (2) family check');

select is(pg_temp.order_of('weekly'), 'W5=1,W3=2,W2=3', 'after all the errors the weekly order is as before');
select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.id('fA'), pg_temp.id('fB'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for every family'
);

select * from finish();
rollback;
