-- E-011-be-2: archive_routine（D-204 (a) の archive_routine・(d)。受入条件 6。F-0805）
-- 押印のある状態でアーカイブし、前後の stamps・energy_ledger・family_state を全列で比べる
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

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
  ('fA', 'e0114000-0000-4000-8000-00000000000a'), ('fB', 'e0114000-0000-4000-8000-00000000000b'),
  ('fC', 'e0114000-0000-4000-8000-00000000000c'),
  ('uA1', 'e0114100-0000-4000-8000-0000000000a1'), ('uA2', 'e0114100-0000-4000-8000-0000000000a2'),
  ('uB1', 'e0114100-0000-4000-8000-0000000000b1'), ('uC1', 'e0114100-0000-4000-8000-0000000000c1'),
  ('uN', 'e0114100-0000-4000-8000-0000000000ff'),
  ('mA1', 'e0114200-0000-4000-8000-0000000000a1'), ('mA2', 'e0114200-0000-4000-8000-0000000000a2'),
  ('mA3', 'e0114200-0000-4000-8000-0000000000a3'), ('mB1', 'e0114200-0000-4000-8000-0000000000b1'),
  ('mB2', 'e0114200-0000-4000-8000-0000000000b2'), ('mC1', 'e0114200-0000-4000-8000-0000000000c1'),
  ('mC2', 'e0114200-0000-4000-8000-0000000000c2'),
  ('xNone', 'e0114200-0000-4000-8000-0000000000e1');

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


-- X = 週 月・水（client 1、3 人の担当）、Y = 週 火（2）、B の 1 件（3）。X に押印と台帳がある
select pg_temp.cres('uA1', 'fA', 1, 'X', 'sun', pg_temp.rw(array[1, 3]), array['mA1', 'mA2', 'mA3'], '07:30');
select pg_temp.cres('uA1', 'fA', 2, 'Y', 'sun', pg_temp.rw(array[2]), array['mA1']);
select pg_temp.cres('uB1', 'fB', 3, 'B', 'star', pg_temp.rd(), array['mB2']);
select pg_temp.seed_stamps(1, 200);
select is((select count(*) from public.stamps where routine_id = pg_temp.rid(1)), 3::bigint, 'setup: X has 3 stamps');

-- アーカイブ: archived_at が入る。過去の押印・台帳・残高は変わらない ---------------------------------------------
select set_config('t.core', pg_temp.core_digest(), true);
select set_config('t.before', (select to_jsonb(r)::text from public.routines r where r.id = pg_temp.rid(1)), true);
select set_config('t.a1', pg_temp.arun('uA2', pg_temp.rid(1))::text, true);
select is(current_setting('t.a1')::jsonb ->> 'outcome', 'archived', 'archive: outcome is archived (by the other adult)');
select ok((select archived_at is not null from public.routines where id = pg_temp.rid(1)), 'archive: archived_at is set');
select is(
  current_setting('t.a1')::jsonb -> 'routine',
  (select jsonb_build_object('id', r.id, 'family_id', r.family_id, 'title', r.title, 'icon', r.icon, 'rule', r.rule,
     'freq', r.freq, 'time_of_day', r.time_of_day, 'sort_order', r.sort_order, 'archived_at', r.archived_at,
     'created_at', r.created_at,
     'assignee_ids', (select jsonb_agg(m.id order by m.created_at, m.id) from public.members m where m.family_id = r.family_id))
   from public.routines r where r.id = pg_temp.rid(1)),
  'archive: returns the routine in the shared shape (with archived_at)'
);
select is(
  (select to_jsonb(r) - 'archived_at' from public.routines r where r.id = pg_temp.rid(1)),
  current_setting('t.before')::jsonb - 'archived_at', 'archive: only archived_at changes in the row'
);
select is(pg_temp.core_digest(), current_setting('t.core'), 'archive: stamps, energy_ledger and family_state are identical in every column before and after');
select is((select count(*) from public.stamps where routine_id = pg_temp.rid(1)), 3::bigint, 'archive: the past stamps remain');
select is((select count(*) from public.routine_assignees where routine_id = pg_temp.rid(1)), 3::bigint, 'archive: the assignee rows remain');
select is((select archived_at is null from public.routines where id = pg_temp.rid(2)), true, 'archive: another routine is not archived');

-- 再送は同じ結果（archived_at を書き換えない）-----------------------------------------------------------------
select set_config('t.all', pg_temp.digest(), true);
select is(pg_temp.arun('uA1', pg_temp.rid(1)) ->> 'outcome', 'unchanged', 'resend: archiving again is unchanged');
select is(pg_temp.digest(), current_setting('t.all'), 'resend: nothing is written (archived_at is not rewritten)');
select is(pg_temp.arun('uA1', pg_temp.rid(1)) -> 'routine', current_setting('t.a1')::jsonb -> 'routine', 'resend: returns the same routine with the first archived_at');

-- 以後、並び替えの対象に出ない / 更新できない / 押せない -----------------------------------------------------------
select is(
  pg_temp.run(pg_temp.id('uA1'), format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fA'), 'weekly', array[pg_temp.rid(2)])) ->> 'outcome',
  'unchanged', 'after archive: the weekly group to reorder is just Y'
);
select is(
  pg_temp.run(pg_temp.id('uA1'), format('select public.reorder_routines(%L, %L, %L)', pg_temp.id('fA'), 'weekly', array[pg_temp.rid(2), pg_temp.rid(1)])) ->> 'error',
  'SC026 stale_order', 'after archive: the archived routine in the list is SC026'
);
select is(
  pg_temp.uerr('uA1', pg_temp.rid(1), 'X', 'sun', pg_temp.rw(array[1, 3]), array['mA1']),
  'SC025 routine_archived', 'after archive: the routine cannot be updated'
);
select is(
  pg_temp.run(pg_temp.id('uA1'), format('select public.stamp(%L, %L, %L, %L)', pg_temp.rid(1), pg_temp.id('mA1'),
    private.family_date(pg_temp.id('fA'), now()), pg_temp.k(300))) ->> 'error',
  'SC002 not_assignable routine_archived', 'after archive: a stamp on the routine is refused (E-002)'
);

-- 判定の順と拒否（何も書かない）-------------------------------------------------------------------------------
select is(pg_temp.aerr('uA1', null), '22023 invalid_argument', 'null: p_routine_id');
select is(pg_temp.aerr('uB1', null), '22023 invalid_argument', 'order: (1) null comes before (2) family check');
select is(pg_temp.aerr('uB1', pg_temp.rid(2)), '42501 not_family_member', 'family: a routine of another family is 42501');
select is(pg_temp.aerr('uA1', pg_temp.rid(3)), '42501 not_family_member', 'family: the other way round');
select is(pg_temp.aerr('uA1', pg_temp.id('xNone')), '42501 not_family_member', 'family: a routine that does not exist is 42501 (same error)');
select is(pg_temp.aerr('uN', pg_temp.rid(2)), '42501 not_family_member', 'family: a user without a family is 42501');
select is(pg_temp.aerr('uB1', pg_temp.rid(1)), '42501 not_family_member', 'family: an archived routine of another family is 42501 (not unchanged)');
select is((select archived_at is null from public.routines where id = pg_temp.rid(2)), true, 'after the errors Y is still not archived');
select is((select archived_at is null from public.routines where id = pg_temp.rid(3)), true, 'after the errors the other family routine is still not archived');

select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.id('fA'), pg_temp.id('fB'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for every family'
);

select * from finish();
rollback;
