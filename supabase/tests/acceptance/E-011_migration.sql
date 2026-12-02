-- E-011-be 受入（QA）条件 13・15: 既存の行の移し替えと seed（F-0829・F-0810）。契約 D-204 (e)(g)・D-145・D-126
begin;
create extension if not exists pgtap with schema extensions;

-- 呼び出しを p_uid のログインユーザー（null は anon）として行う。エラーは {"err": "SQLSTATE message|detail"} で返す
create function pg_temp.run(p_uid text, p_sql text) returns jsonb language plpgsql as $$
declare v jsonb; s text; m text; d text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '{"role":"anon"}'
    else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  perform set_config('role', case when p_uid is null then 'anon' else 'authenticated' end, true);
  execute p_sql into v;
  perform set_config('role', 'none', true);
  return v;
exception when others then
  get stacked diagnostics s = returned_sqlstate, m = message_text, d = pg_exception_detail;
  return jsonb_build_object('err', s || ' ' || m || case when coalesce(d, '') <> '' then '|' || d else '' end);
end;
$$;

-- 使い捨ての家族を 1 つ作り id を返す。大人 p_adults 人（先頭がログインユーザー）と子ども p_kids 人
create function pg_temp.mk_family(p_uid text, p_name text, p_kids int default 0) returns uuid language plpgsql as $$
declare f uuid; a text;
begin
  insert into auth.users (id, email) values (p_uid::uuid, p_name || '-' || p_uid || '@example.test');
  insert into public.families (name) values (p_name) returning id into f;
  insert into public.members (family_id, user_id, display_name, icon, role) values (f, p_uid::uuid, 'おとな', 'preset1', 'adult');
  insert into public.members (family_id, display_name, icon, role)
  select f, 'こども' || i, 'preset3', 'child' from generate_series(1, p_kids) i;
  return f;
end;
$$;

-- 家族の 5 テーブルの中身をまるごと文字列にする（前後で比べて「何も書かない」を確かめる）
create function pg_temp.snap(p_family uuid) returns text language sql as $$
  select concat_ws(E'\n',
    (select string_agg(r::text, E'\n' order by r.id) from public.routines r where r.family_id = p_family),
    (select string_agg(a::text, E'\n' order by a.routine_id, a.member_id) from public.routine_assignees a where a.family_id = p_family),
    (select string_agg(s::text, E'\n' order by s.id) from public.stamps s where s.family_id = p_family),
    (select string_agg(l::text, E'\n' order by l.id) from public.energy_ledger l where l.family_id = p_family),
    (select string_agg(s::text, E'\n' order by s.family_id) from public.family_state s where s.family_id = p_family));
$$;

create function pg_temp.rule(p_freq text, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('freq', p_freq, 'interval', 1, 'start_date', '2026-12-01') || p_extra;
$$;

create function pg_temp.create_sql(p_family uuid, p_client uuid, p_title text, p_icon text, p_rule jsonb, p_assignees uuid[], p_time text)
returns text language sql as $$
  select format('select public.create_routine(%L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::uuid[], %L)',
    p_family, p_client, p_title, p_icon, p_rule, p_assignees, p_time);
$$;
create function pg_temp.update_sql(p_id uuid, p_title text, p_icon text, p_rule jsonb, p_assignees uuid[], p_time text)
returns text language sql as $$
  select format('select public.update_routine(%L::uuid, %L, %L, %L::jsonb, %L::uuid[], %L)',
    p_id, p_title, p_icon, p_rule, p_assignees, p_time);
$$;

select plan(29);
-- 移し替え前の意味（D-125・D-031）をここに別に書く。daily・irregular は毎日、weekly は曜日、monthly は日付（無い日は月末、複数は最小の日だけ。D-145）
create function pg_temp.old_on(p_freq text, p_wd int[], p_md int[], d date) returns boolean language sql immutable as $$
  select case p_freq when 'weekly' then extract(isodow from d)::int = any (p_wd)
    when 'monthly' then extract(day from d)::int = least((select min(x) from unnest(p_md) x), extract(day from date_trunc('month', d) + interval '1 month' - interval '1 day')::int)
    else true end;
$$;
select set_config('t.u', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11M', 1)::text, true);

-- migration の手順を、規則の列の無い形に戻した表で、そのまま追う: 列を消す → 古い形の行を入れる → 移し替えの UPDATE
alter table public.routines disable trigger routines_fill_rule;
alter table public.routines alter column rule drop not null;
alter table public.routines alter column freq drop not null;
create temp table old(ord int, title text, f text, wd int[], md int[], want jsonb);
insert into old values
  (1, 'daily', 'daily', null, null, '{"freq":"daily","interval":1}'),
  (2, 'weekly 1 3 5', 'weekly', '{1,3,5}', null, '{"freq":"weekly","interval":1,"weekdays":[1,3,5]}'),
  (3, 'weekly 7', 'weekly', '{7}', null, '{"freq":"weekly","interval":1,"weekdays":[7]}'),
  (4, 'monthly 15', 'monthly', null, '{15}', '{"freq":"monthly","interval":1,"month_day":15}'),
  (5, 'monthly 31', 'monthly', null, '{31}', '{"freq":"monthly","interval":1,"month_day":31}'),
  (6, 'monthly 20 and 5', 'monthly', null, '{20,5}', '{"freq":"monthly","interval":1,"month_day":5}'),
  (7, 'irregular', 'irregular', null, null, '{"freq":"anytime","interval":1}');
insert into public.routines (family_id, title, icon, frequency, weekdays, month_days, sort_order, created_at, rule)
select current_setting('t.f')::uuid, title, 'drop', f, wd::smallint[], md::smallint[], ord, '2026-11-30 18:59:59+00', null from old;
select is((select count(*)::int from public.routines where family_id = current_setting('t.f')::uuid and rule is null), 7, 'setup: 7 rows in the old shape');
update public.routines r set rule = private.legacy_rule(r.frequency, r.weekdays, r.month_days, private.family_date(r.family_id, r.created_at)) where r.family_id = current_setting('t.f')::uuid;
alter table public.routines alter column rule set not null;
alter table public.routines alter column freq set not null;
alter table public.routines enable trigger routines_fill_rule;

select is((select r.rule from public.routines r where r.family_id = current_setting('t.f')::uuid and r.title = old.title),
  jsonb_build_object('freq', null, 'interval', null, 'weekdays', null, 'month_day', null, 'week_of_month', null, 'weekday', null, 'month', null, 'until', null, 'count', null, 'start_date', '2026-11-30') || want,
  'AC13: ' || old.title || ' becomes the rule of D-145 (start_date is the family date of created_at, 03:59:59 JST is the day before)') from old order by ord;
select is((select count(*)::int from public.routines r where r.family_id = current_setting('t.f')::uuid and private.normalize_rule(r.rule) is distinct from r.rule), 0, 'AC13: every moved rule is valid');
select is((select count(*)::int from public.routines where family_id = current_setting('t.f')::uuid and time_of_day is null and client_id is null), 7, 'AC13: time_of_day is null');
-- 移し替えの前と後で同じ日に同じ予定（800 日）
select is((select count(*)::int from generate_series(date '2026-11-30', date '2029-02-28', interval '1 day') g
  join public.routines r on r.family_id = current_setting('t.f')::uuid and r.title = old.title
  where private.is_scheduled(r.rule, g::date) is distinct from pg_temp.old_on(old.f, old.wd, old.md, g::date)), 0, 'AC13: ' || old.title || ' is on the same days before and after') from old order by ord;
-- 規則を渡さない insert（E-002 の seed・テストの形）も同じ規則で埋まる
insert into public.routines (family_id, title, icon, frequency, weekdays, sort_order, created_at) values (current_setting('t.f')::uuid, 'via trigger', 'drop', 'weekly', '{3,1}', 8, '2026-12-01 19:00+00');
select is((select rule ->> 'weekdays' || ' ' || (rule ->> 'start_date') || ' ' || freq from public.routines where family_id = current_setting('t.f')::uuid and title = 'via trigger'), '[1, 3] 2026-12-02 weekly', 'AC13: insert without a rule is filled the same way');
insert into public.routines (family_id, title, icon, sort_order) values (current_setting('t.f')::uuid, 'defaults', 'drop', 9);
select is((select freq from public.routines where family_id = current_setting('t.f')::uuid and title = 'defaults'), 'daily', 'AC13: frequency and sort_order alone still work');
-- 古い行を新しい RPC で編集できる（移した規則のまま unchanged になる）
insert into public.routine_assignees (family_id, routine_id, member_id)
select family_id, id, (select id from public.members m where m.family_id = r.family_id and m.role = 'adult') from public.routines r where family_id = current_setting('t.f')::uuid and title = 'daily';
select is(pg_temp.run(current_setting('t.u'), (select pg_temp.update_sql(id, title, icon, rule, (select array_agg(member_id) from public.routine_assignees where routine_id = r.id), null) from public.routines r where family_id = current_setting('t.f')::uuid and title = 'daily')) ->> 'outcome', 'unchanged', 'AC13: a moved routine can be saved again as it is');

-- 条件 13・15: seed の家族。予定は 4 件のまま、へんしゅう家族が足されている（押印は e2e が触るので見ない。D-201 (1)）
select is((select string_agg(r ->> 'title', ',' order by o) from jsonb_array_elements(pg_temp.run('40000000-0000-4000-8000-000000000001',
  format('select public.get_today(%L::uuid, %L::timestamptz)', '10000000-0000-4000-8000-000000000001', '2099-06-01 12:00+09')) -> 'rows') with ordinality x(r, o)
  where r ->> 'routine_id' like '30000000-%'), '水を飲む,ストレッチ,早めに寝る,絵本を読む', 'AC13: the seed family still has its 4 daily rows in order');
select is((select string_agg(a.member_id::text, ',' order by m.created_at) from public.routine_assignees a join public.members m on m.id = a.member_id where a.routine_id = '30000000-0000-4000-8000-000000000003'),
  '20000000-0000-4000-8000-000000000001,20000000-0000-4000-8000-000000000002,20000000-0000-4000-8000-000000000003', 'AC15: seed assignees unchanged');
select is((select string_agg(display_name || ':' || icon || ':' || role || ':' || coalesce(user_id::text, '-'), ' ' order by created_at) from public.members where family_id = '10000000-0000-4000-8000-000000000003'),
  'おとなA:preset5:adult:40000000-0000-4000-8000-000000000004 おとなB:preset6:adult:40000000-0000-4000-8000-000000000005 ちびっこ:preset7:child:-', 'AC15: members of the editing family (D-126)');
select is((select name || ' ' || timezone || ' ' || day_start_hour from public.families where id = '10000000-0000-4000-8000-000000000003'), 'へんしゅう家族 Asia/Tokyo 4', 'AC15: the editing family');
select is((select string_agg(email, ',' order by email) from auth.users where id in ('40000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000005')), 'test-edit-a@example.com,test-edit-b@example.com', 'AC15: the two editing users');
select is((select count(*)::int from auth.identities where user_id in ('40000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000005')), 2, 'AC15: they can sign in (identities exist)');
select is((select count(*)::int from public.members where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')), 4, 'AC15: the older seed families keep their members');
-- 列と制約（契約 (e)）
select is((select string_agg(column_name || ':' || is_nullable || ':' || is_generated, ' ' order by column_name) from information_schema.columns
  where table_schema = 'public' and table_name = 'routines' and column_name in ('rule', 'freq', 'time_of_day', 'client_id', 'create_request')),
  'client_id:YES:NEVER create_request:YES:NEVER freq:NO:ALWAYS rule:NO:NEVER time_of_day:YES:NEVER', 'AC13: the added columns');
select throws_ok($$ insert into public.routines (family_id, title, icon, sort_order, time_of_day) select current_setting('t.f')::uuid, 'x', 'drop', 1, '24:00' $$, '23514', null, 'AC13: the table itself rejects a bad time');
select * from finish();
rollback;
