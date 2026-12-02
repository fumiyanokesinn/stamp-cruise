-- E-011-be 受入（QA）条件 8〜10: 予定の計算（F-0824・F-0825・F-0826）。契約 D-204 (c)・D-141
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

select plan(228);
-- 曜日は記憶に頼らない
select is(extract(isodow from d::date)::int, w, 'calendar: ' || d || ' isodow') from (values ('2026-12-01',2),('2026-12-02',3),('2026-12-06',7),('2026-12-25',5),('2026-12-30',3),('2027-01-29',5)) v(d, w);

select set_config('t.u', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11S', 0)::text, true);
create function pg_temp.m() returns uuid[] language sql as $$ select array_agg(id) from public.members where family_id = current_setting('t.f')::uuid $$;
create temp table ex(grp text, ord int, label text, freq text, extra jsonb, yes date[], no date[]);
insert into ex select 'AC8', * from (values
  (1,'once','once','{"start_date":"2026-12-02"}'::jsonb,array['2026-12-02']::date[],array['2026-12-01','2026-12-03','2027-12-02']::date[]),
  (2,'daily','daily','{}'::jsonb,array['2026-12-01','2026-12-02','2027-03-01']::date[],array['2026-11-30']::date[]),
  (3,'daily every 3','daily','{"interval":3}'::jsonb,array['2026-12-01','2026-12-04','2026-12-07','2026-12-31']::date[],array['2026-12-02','2026-12-03','2026-12-05','2026-11-28']::date[]),
  (4,'weekly Wed','weekly','{"weekdays":[3]}'::jsonb,array['2026-12-02','2026-12-09','2026-12-30','2027-01-06']::date[],array['2026-12-01','2026-12-03','2026-12-08','2026-11-25']::date[]),
  (5,'weekdays Mon-Fri','weekly','{"weekdays":[1,2,3,4,5],"start_date":"2026-12-02"}'::jsonb,array['2026-12-02','2026-12-03','2026-12-04','2026-12-07']::date[],array['2026-12-01','2026-12-05','2026-12-06']::date[]),
  (6,'every 2 weeks Mon Wed Fri (start Wed)','weekly','{"weekdays":[1,3,5],"interval":2,"start_date":"2026-12-02"}'::jsonb,array['2026-12-02','2026-12-04','2026-12-14','2026-12-16','2026-12-18','2026-12-28']::date[],array['2026-11-30','2026-12-07','2026-12-09','2026-12-11','2026-12-21','2026-12-23']::date[]),
  (7,'monthly 2','monthly','{"month_day":2}'::jsonb,array['2026-12-02','2027-01-02']::date[],array['2026-12-01','2026-12-03','2027-01-03']::date[]),
  (8,'monthly first Wed','monthly','{"week_of_month":1,"weekday":3}'::jsonb,array['2026-12-02','2027-01-06']::date[],array['2026-12-09','2027-01-13']::date[]),
  (9,'monthly last Wed','monthly','{"week_of_month":-1,"weekday":3}'::jsonb,array['2026-12-30','2027-01-27']::date[],array['2026-12-23','2027-01-20']::date[]),
  (10,'every 3 months on 15','monthly','{"month_day":15,"interval":3}'::jsonb,array['2026-12-15','2027-03-15','2027-06-15']::date[],array['2027-01-15','2027-02-15','2027-04-15']::date[]),
  (11,'yearly 12/2','yearly','{"month":12,"month_day":2}'::jsonb,array['2026-12-02','2027-12-02']::date[],array['2026-12-03','2027-12-01','2027-11-02']::date[]),
  (12,'anytime','anytime','{"start_date":"2026-12-02"}'::jsonb,array['2026-12-02','2026-12-03','2030-01-01']::date[],array['2026-12-01']::date[]),
  (13,'start Tue, weekly Wed','weekly','{"weekdays":[3],"start_date":"2026-12-08"}'::jsonb,array['2026-12-09','2026-12-16']::date[],array['2026-12-08','2026-12-02']::date[])) v(a,b,c,d,e,f);
insert into ex select 'AC9', * from (values
  (1,'monthly 31','monthly','{"month_day":31}'::jsonb,array['2026-12-31','2027-01-31','2027-02-28','2027-03-31','2027-04-30','2028-02-29']::date[],array['2026-12-30','2027-02-27','2027-03-01','2027-03-30','2027-04-29','2028-02-28']::date[]),
  (2,'monthly 30','monthly','{"month_day":30}'::jsonb,array['2027-01-30','2027-02-28','2028-02-29','2027-03-30','2027-04-30']::date[],array['2027-01-31','2028-02-28','2027-03-01','2027-03-31']::date[]),
  (3,'monthly 29','monthly','{"month_day":29}'::jsonb,array['2027-02-28','2028-02-29','2027-03-29']::date[],array['2027-02-27','2028-02-28','2027-03-28','2027-03-01']::date[]),
  (4,'yearly 2/29','yearly','{"month":2,"month_day":29}'::jsonb,array['2027-02-28','2028-02-29','2029-02-28']::date[],array['2028-02-28','2027-02-27','2027-03-01','2028-03-01']::date[]),
  (5,'fifth Wed','monthly','{"week_of_month":5,"weekday":3}'::jsonb,array['2026-12-30','2027-03-31']::date[],array['2026-12-23','2027-01-01','2027-01-02','2027-01-03','2027-01-04','2027-01-05','2027-01-06','2027-01-07','2027-01-08','2027-01-09','2027-01-10','2027-01-11','2027-01-12','2027-01-13','2027-01-14','2027-01-15','2027-01-16','2027-01-17','2027-01-18','2027-01-19','2027-01-20','2027-01-21','2027-01-22','2027-01-23','2027-01-24','2027-01-25','2027-01-26','2027-01-27','2027-01-28','2027-01-29','2027-01-30','2027-01-31']::date[]),
  (6,'last Fri','monthly','{"week_of_month":-1,"weekday":5}'::jsonb,array['2026-12-25','2027-01-29']::date[],array['2026-12-18','2027-01-22']::date[]),
  (7,'every 2 weeks Sun Mon (start Wed)','weekly','{"weekdays":[7,1],"interval":2,"start_date":"2026-12-02"}'::jsonb,array['2026-12-06','2026-12-14','2026-12-20','2026-12-28']::date[],array['2026-11-30','2026-12-07','2026-12-13','2026-12-21','2026-12-27']::date[]),
  (8,'every 2 months on 15 (start Nov)','monthly','{"month_day":15,"interval":2,"start_date":"2026-11-10"}'::jsonb,array['2026-11-15','2027-01-15','2027-03-15']::date[],array['2026-12-15','2027-02-15']::date[]),
  (9,'every 2 years 1/15 (start Dec)','yearly','{"month":1,"month_day":15,"interval":2}'::jsonb,array['2028-01-15','2030-01-15']::date[],array['2027-01-15','2029-01-15']::date[]),
  (10,'every 2 weeks over new year (start Dec 23 Wed)','weekly','{"weekdays":[3],"interval":2,"start_date":"2026-12-23"}'::jsonb,array['2026-12-23','2027-01-06','2027-01-20']::date[],array['2026-12-30','2027-01-13']::date[])) v(a,b,c,d,e,f);
insert into ex select 'AC10', * from (values
  (1,'until','daily','{"until":"2026-12-05"}'::jsonb,array['2026-12-04','2026-12-05']::date[],array['2026-12-06','2027-12-05']::date[]),
  (2,'count 3 daily','daily','{"count":3}'::jsonb,array['2026-12-01','2026-12-02','2026-12-03']::date[],array['2026-12-04','2026-12-05']::date[]),
  (3,'count 3 monthly 31','monthly','{"month_day":31,"count":3}'::jsonb,array['2026-12-31','2027-01-31','2027-02-28']::date[],array['2027-03-31','2027-04-30']::date[]),
  (4,'count 3 weekly Wed (start Tue)','weekly','{"weekdays":[3],"count":3}'::jsonb,array['2026-12-02','2026-12-09','2026-12-16']::date[],array['2026-12-01','2026-12-23']::date[]),
  (5,'count 2 fifth Wed','monthly','{"week_of_month":5,"weekday":3,"count":2}'::jsonb,array['2026-12-30','2027-03-31']::date[],array['2027-06-30']::date[]),
  (6,'count 2 yearly 2/29','yearly','{"month":2,"month_day":29,"count":2}'::jsonb,array['2027-02-28','2028-02-29']::date[],array['2029-02-28']::date[])) v(a,b,c,d,e,f);

select is((select count(*)::int from ex where pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), left(grp || ord, 20), 'star',
  pg_temp.rule(freq, extra), pg_temp.m(), null)) ->> 'outcome' = 'created'), (select count(*)::int from ex), 'setup: every example routine is created');

-- get_today を、例に出てくる日ごとに 1 回呼ぶ（その日の正午 JST）
create temp table days as select distinct d from ex, unnest(yes || no) d;
create temp table today as
select d, x.r ->> 'title' as title, x.r ->> 'section' as section
from days, jsonb_array_elements(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), d || ' 12:00+09')) -> 'rows') x(r);
select is(exists (select 1 from today t where t.d = x.d and t.title = grp || ord), true, grp || ' ' || label || ': on ' || x.d)
from ex, unnest(yes) x(d) order by grp, ord, x.d;
select is(exists (select 1 from today t where t.d = x.d and t.title = grp || ord), false, grp || ' ' || label || ': not on ' || x.d)
from ex, unnest(no) x(d) order by grp, ord, x.d;
-- once は scheduled、anytime だけが anytime の区分（Q-029 A・D-076）
select is((select string_agg(distinct t.section, ',') from today t join ex on t.title = grp || ord where ex.freq <> 'anytime'), 'scheduled', 'AC8: everything but anytime is in the scheduled section (once too)');
select is((select string_agg(distinct t.section, ',') from today t join ex on t.title = grp || ord where ex.freq = 'anytime'), 'anytime', 'AC8: anytime is in the anytime section');
-- 条件 10: 終わっても archived_at は null のまま
select is((select count(*)::int from public.routines where family_id = current_setting('t.f')::uuid and archived_at is not null), 0, 'AC10: finished routines stay with archived_at null');
-- 条件 10: 押印の有無で count が変わらない（count 3 daily に 1 日目だけ押印を足す）
insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
select current_setting('t.f')::uuid, r.id, (pg_temp.m())[1], date '2026-12-01', gen_random_uuid(), (pg_temp.m())[1] from public.routines r where r.family_id = current_setting('t.f')::uuid and r.title = 'AC102';
select is((select string_agg(v, ',' order by o) from (select o, (exists (select 1 from jsonb_array_elements(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), d || ' 12:00+09')) -> 'rows') x(r) where x.r ->> 'title' = 'AC102'))::text as v
  from unnest(array['2026-12-01','2026-12-02','2026-12-03','2026-12-04']) with ordinality u(d, o)) z), 'true,true,true,false', 'AC10: stamping or not stamping does not change the count');
-- 条件 8: アーカイブ済みは出ない
select is(pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', (select id from public.routines where family_id = current_setting('t.f')::uuid and title = 'AC82'))) ->> 'outcome', 'archived', 'AC8: archive daily');
select is((select count(*)::int from jsonb_array_elements(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), '2026-12-02 12:00+09')) -> 'rows') x(r) where x.r ->> 'title' = 'AC82'), 0, 'AC8: an archived routine is not on the list');

-- 日付の切り替え: day_start_hour（4・0・6・23）とタイムゾーン
create function pg_temp.today_date(p_at text) returns text language sql as $$
  select pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), p_at)) ->> 'date' $$;
create function pg_temp.set_clock(p_tz text, p_hour int) returns void language sql as $$
  update public.families set timezone = p_tz, day_start_hour = p_hour where id = current_setting('t.f')::uuid $$;
select pg_temp.set_clock('Asia/Tokyo', 4);
select is(pg_temp.today_date('2026-12-02 03:59:59+09'), '2026-12-01', 'AC8: 03:59 JST is the day before');
select is(pg_temp.today_date('2026-12-02 04:00:00+09'), '2026-12-02', 'AC8: 04:00 JST is the day');
select pg_temp.set_clock('Asia/Tokyo', 0);
select is(pg_temp.today_date('2026-12-01 23:59:59+09'), '2026-12-01', 'AC8: hour 0, 23:59');
select is(pg_temp.today_date('2026-12-02 00:00:00+09'), '2026-12-02', 'AC8: hour 0, 00:00');
select pg_temp.set_clock('Asia/Tokyo', 6);
select is(pg_temp.today_date('2026-12-02 05:59:59+09'), '2026-12-01', 'AC8: hour 6, 05:59');
select is(pg_temp.today_date('2026-12-02 06:00:00+09'), '2026-12-02', 'AC8: hour 6, 06:00');
select pg_temp.set_clock('America/New_York', 4);
select is(pg_temp.today_date('2026-12-02 08:59:59+00'), '2026-12-01', 'AC8: New York, 03:59 local');
select is(pg_temp.today_date('2026-12-02 09:00:00+00'), '2026-12-02', 'AC8: New York, 04:00 local');
select pg_temp.set_clock('Asia/Tokyo', 4);
-- 予定も切り替えに従う（once 12/2 は 12/3 03:59 まで出て 04:00 から出ない）
select is((select count(*)::int from jsonb_array_elements(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), at)) -> 'rows') x(r) where x.r ->> 'title' = 'AC81'), n, 'AC8: once at ' || at)
from (values ('2026-12-02 03:59:59+09', 0), ('2026-12-02 04:00+09', 1), ('2026-12-03 03:59:59+09', 1), ('2026-12-03 04:00+09', 0)) v(at, n);
-- p_at の範囲（D-206）
select is(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), at)) ->> 'err', '22023 invalid_argument', 'D-206: p_at ' || coalesce(at, 'null') || ' is rejected')
from unnest(array['1999-12-31 23:59:59+00','2100-01-01 00:00+00','infinity','-infinity',null]) at;
select isnt(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid, %L::timestamptz)', current_setting('t.f'), at)) ->> 'date', null, 'D-206: p_at ' || at || ' is accepted') from unnest(array['2000-01-01 00:00+00','2099-12-31 23:59:59+00']) at;

select * from finish();
rollback;
