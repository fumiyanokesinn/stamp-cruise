-- E-011-be 受入（QA）条件 8〜10・12: 実装と別の作り方の「ものさし」と、規則を総当たりで比べる。例の表（D-143）の全件も比べる（F-0825・F-0826・F-0828）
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

-- 実装と別の作り方の「ものさし」。周期の始まりを並べ、そこから日を作り、start・until で切り、番号を振って count で切る
create function pg_temp.month_day_of(p_first date, p_rule jsonb) returns date language sql immutable as $$
  with days as (select d::date as d from generate_series(p_first, p_first + interval '1 month' - interval '1 day', interval '1 day') d),
  hits as (select d, row_number() over (order by d) as n, row_number() over (order by d desc) as back from days where extract(isodow from d) = (p_rule ->> 'weekday')::int)
  select case
    when p_rule ->> 'month_day' is not null then least(p_first + (p_rule ->> 'month_day')::int - 1, (p_first + interval '1 month' - interval '1 day')::date)
    when (p_rule ->> 'week_of_month')::int = -1 then (select d from hits where back = 1)
    else (select d from hits where n = (p_rule ->> 'week_of_month')::int) end;
$$;
create function pg_temp.ref(p_rule jsonb, p_upto date) returns setof date language sql as $$
  with b as (select (p_rule ->> 'start_date')::date as st, (p_rule ->> 'interval')::int as iv, p_rule ->> 'freq' as f),
  raw as (
    select g::date as d from b, generate_series(b.st, p_upto, make_interval(days => b.iv)) g where b.f = 'daily'
    union select b.st from b where b.f = 'once'
    union select g::date from b, generate_series(b.st, p_upto, interval '1 day') g where b.f = 'anytime'
    union select (g::date + wd::int - 1) from b, generate_series(date_trunc('week', b.st), p_upto, make_interval(weeks => b.iv)) g,
      jsonb_array_elements_text(case when jsonb_typeof(p_rule -> 'weekdays') = 'array' then p_rule -> 'weekdays' else '[]' end) wd where b.f = 'weekly'
    union select pg_temp.month_day_of(g::date, p_rule) from b, generate_series(date_trunc('month', b.st::timestamp), p_upto, make_interval(months => b.iv)) g where b.f = 'monthly'
    union select pg_temp.month_day_of(make_date(extract(year from g)::int, (p_rule ->> 'month')::int, 1), p_rule)
      from b, generate_series(date_trunc('year', b.st::timestamp), p_upto::timestamp + interval '1 year', make_interval(years => b.iv)) g where b.f = 'yearly'
  ),
  numbered as (select d, row_number() over (order by d) as n from raw, b where d is not null and d >= b.st)
  select d from numbered
  where d <= p_upto and (p_rule ->> 'until' is null or d <= (p_rule ->> 'until')::date)
    and (p_rule ->> 'count' is null or n <= (p_rule ->> 'count')::int);
$$;

\set cases `cat ../database/E-011_schedule_cases.json`
select plan(14);

-- ものさし自体の点検（手で数えた値）
select is((select array_agg(d order by d) from pg_temp.ref('{"freq":"monthly","interval":1,"month_day":31,"start_date":"2026-12-01","count":3}', date '2027-12-31') d),
  array['2026-12-31','2027-01-31','2027-02-28']::date[], 'ref: monthly 31, count 3');
select is((select array_agg(d order by d) from pg_temp.ref('{"freq":"weekly","interval":2,"weekdays":[1,7],"start_date":"2026-12-02"}', date '2026-12-28') d),
  array['2026-12-06','2026-12-14','2026-12-20','2026-12-28']::date[], 'ref: every 2 weeks Sun and Mon');
select is((select array_agg(d order by d) from pg_temp.ref('{"freq":"yearly","interval":1,"month":2,"month_day":29,"start_date":"2026-12-01"}', date '2029-12-31') d),
  array['2027-02-28','2028-02-29','2029-02-28']::date[], 'ref: yearly 2/29');
select is((select array_agg(d order by d) from pg_temp.ref('{"freq":"monthly","interval":1,"week_of_month":5,"weekday":3,"start_date":"2026-12-01"}', date '2027-04-30') d),
  array['2026-12-30','2027-03-31']::date[], 'ref: fifth Wednesday');

-- 例の表の全件
create temp table cases as select t.ord, t.c ->> 'name' as name, t.c -> 'rule' as rule, k ->> 'date' as date, (k ->> 'scheduled')::boolean as scheduled
from jsonb_array_elements(:'cases'::jsonb) with ordinality t(c, ord), jsonb_array_elements(t.c -> 'checks') k;
select cmp_ok((select count(*)::int from cases), '>=', 850, 'AC12: the table has 850 or more checks');
select is_empty($$ select name, date, scheduled from cases where private.is_scheduled(rule, date::date) is distinct from scheduled $$, 'AC12: the implementation agrees with every check');
create temp table case_refs as
select x.rule, (select coalesce(array_agg(r), '{}') from pg_temp.ref(x.rule, (select max(c.date::date) from cases c where c.rule = x.rule)) r) as days
from (select distinct rule from cases) x;
select is_empty($$ select c.name, c.date, c.scheduled from cases c join case_refs f on f.rule = c.rule where (c.date::date = any (f.days)) is distinct from c.scheduled $$, 'AC12: the independent reference agrees with every check');
select is((select count(distinct name)::int from cases where rule ->> 'count' is not null) > 0
  and (select count(*)::int from cases where rule ->> 'until' is not null) > 0
  and (select count(*)::int from cases where rule ->> 'week_of_month' = '5') > 0
  and (select count(*)::int from cases where rule ->> 'week_of_month' = '-1') > 0
  and (select count(*)::int from cases where rule ->> 'month_day' in ('29','30','31')) > 0
  and (select count(*)::int from cases where (rule ->> 'interval')::int > 1) > 0
  and (select count(*)::int from cases where rule ->> 'freq' = 'weekly' and (rule -> 'weekdays') @> '7') > 0
  and (select count(*)::int from cases where date like '2028-02-29') > 0, true, 'AC12: the table covers until, count, fifth week, last week, month ends, interval, Sunday and the leap day');
select is((select string_agg(distinct rule ->> 'freq', ',' order by rule ->> 'freq') from cases), 'anytime,daily,monthly,once,weekly,yearly', 'AC12: the table has all six kinds');

-- 総当たり: 規則 × 開始日 × 終わり。実装とものさしを 420 日ぶん（年ごとは 4 年ぶん）1 日ずつ比べる
create temp table starts(s date);
insert into starts values ('2026-11-29'), ('2026-12-02'), ('2026-12-31'), ('2027-01-31'), ('2028-02-29');
create temp table shapes(sh jsonb, span int);
insert into shapes
select jsonb_build_object('freq', 'daily', 'interval', i), 420 from unnest(array[1, 2, 3, 7, 99]) i
union all select jsonb_build_object('freq', 'weekly', 'interval', i, 'weekdays', w), 420
  from unnest(array[1, 2, 3]) i, unnest(array['[3]', '[1,2,3,4,5]', '[1,3,5]', '[7]', '[1,7]', '[2,6]']::jsonb[]) w
union all select jsonb_build_object('freq', 'monthly', 'interval', i, 'month_day', d), 420 from unnest(array[1, 2, 5]) i, unnest(array[1, 2, 15, 28, 29, 30, 31]) d
union all select jsonb_build_object('freq', 'monthly', 'interval', i, 'week_of_month', w, 'weekday', d), 420
  from unnest(array[1, 2]) i, unnest(array[-1, 1, 2, 4, 5]) w, unnest(array[1, 3, 7]) d
union all select jsonb_build_object('freq', 'yearly', 'interval', i, 'month', m, 'month_day', d), 1500
  from unnest(array[1, 2]) i, (values (1, 31), (2, 28), (2, 29), (12, 2), (12, 31)) v(m, d)
union all select '{"freq":"once","interval":1}', 60
union all select '{"freq":"anytime","interval":1}', 60;
create temp table ends(e jsonb);
insert into ends values ('{}'), ('{"count":1}'), ('{"count":3}'), ('{"until":"+45"}');
create temp table sweep as
select jsonb_build_object('weekdays', null, 'month_day', null, 'week_of_month', null, 'weekday', null, 'month', null, 'until', null, 'count', null)
  || sh || jsonb_build_object('start_date', s) || case when e ? 'until' then jsonb_build_object('until', s + 45) else e end as rule, s, span
from starts, shapes, ends where not (sh ->> 'freq' in ('once', 'anytime') and e <> '{}');
select cmp_ok((select count(*)::int from sweep), '>', 1500, 'sweep: more than 1500 rules');
-- ものさしは規則ごとに 1 回だけ作り、日の配列にして比べる
create temp table refs as
select w.rule, w.s, w.span, coalesce((select array_agg(r) from pg_temp.ref(w.rule, w.s + w.span) r), '{}'::date[]) as days from sweep w;
create temp table bad as
select w.rule, g::date as d
from refs w, lateral generate_series((w.s - 5)::timestamp, (w.s + w.span)::timestamp, interval '1 day') g
where private.is_scheduled(w.rule, g::date) is distinct from (g::date = any (w.days));
select is_empty('select rule, d from bad limit 10', 'sweep: the implementation and the reference agree on every day');
select is((select count(*)::int from sweep w where private.is_scheduled(w.rule, w.s - 1)), 0, 'sweep: nothing is scheduled before start_date');
select is((select count(*)::int from sweep w where private.normalize_rule(w.rule) is distinct from w.rule), 0, 'sweep: every rule is valid and already in the stored form');
select is((select count(*)::int from sweep w where w.rule ->> 'count' = '1' and (select count(*) from generate_series(w.s, w.s + w.span, interval '1 day') g where private.is_scheduled(w.rule, g::date)) > 1), 0, 'sweep: count 1 gives at most one day');
select * from finish();
rollback;
