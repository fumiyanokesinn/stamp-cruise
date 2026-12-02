-- E-011-be 受入（QA）条件 3: 規則と時間帯の検査（F-0822）。契約 D-204 (d)・D-140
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

select plan(210);
select set_config('t.u', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11R')::text, true);
select set_config('t.m', (select array_agg(id)::text from public.members where family_id = current_setting('t.f')::uuid), true);
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'もと', 'star', pg_temp.rule('daily'), current_setting('t.m')::uuid[], null)) ->> 'outcome', 'created', 'setup: a routine to update');
select set_config('t.r', (select id::text from public.routines where family_id = current_setting('t.f')::uuid), true);

create temp table bad(ord int, label text, rule jsonb, want text);
insert into bad values
  (1,'freq "hourly"', pg_temp.rule('hourly', '{}'), 'SC021 invalid_rule|freq'),
  (2,'freq "WEEKLY"', pg_temp.rule('WEEKLY', '{}'), 'SC021 invalid_rule|freq'),
  (3,'freq ""', pg_temp.rule('', '{}'), 'SC021 invalid_rule|freq'),
  (4,'freq null', pg_temp.rule('daily', '{"freq":null}'), 'SC021 invalid_rule|freq'),
  (5,'freq missing', (pg_temp.rule('daily', '{}')) - 'freq', 'SC021 invalid_rule|freq'),
  (6,'freq number', pg_temp.rule('daily', '{"freq":1}'), 'SC021 invalid_rule|freq'),
  (7,'interval 0', pg_temp.rule('daily', '{"interval":0}'), 'SC021 invalid_rule|interval'),
  (8,'interval 100', pg_temp.rule('daily', '{"interval":100}'), 'SC021 invalid_rule|interval'),
  (9,'interval null', pg_temp.rule('daily', '{"interval":null}'), 'SC021 invalid_rule|interval'),
  (10,'interval -1', pg_temp.rule('daily', '{"interval":-1}'), 'SC021 invalid_rule|interval'),
  (11,'interval 1.5', pg_temp.rule('daily', '{"interval":1.5}'), 'SC021 invalid_rule|interval'),
  (12,'interval "1"', pg_temp.rule('daily', '{"interval":"1"}'), 'SC021 invalid_rule|interval'),
  (13,'interval missing', (pg_temp.rule('daily', '{}')) - 'interval', 'SC021 invalid_rule|interval'),
  (14,'once interval 2', pg_temp.rule('once', '{"interval":2}'), 'SC021 invalid_rule|interval'),
  (15,'anytime interval 2', pg_temp.rule('anytime', '{"interval":2}'), 'SC021 invalid_rule|interval'),
  (16,'weekly no weekdays', pg_temp.rule('weekly', '{}'), 'SC021 invalid_rule|weekdays'),
  (17,'weekly weekdays []', pg_temp.rule('weekly', '{"weekdays":[]}'), 'SC021 invalid_rule|weekdays'),
  (18,'weekly weekdays [0]', pg_temp.rule('weekly', '{"weekdays":[0]}'), 'SC021 invalid_rule|weekdays'),
  (19,'weekly weekdays [8]', pg_temp.rule('weekly', '{"weekdays":[8]}'), 'SC021 invalid_rule|weekdays'),
  (20,'weekly weekdays [1,1]', pg_temp.rule('weekly', '{"weekdays":[1,1]}'), 'SC021 invalid_rule|weekdays'),
  (21,'weekly weekdays [1,8]', pg_temp.rule('weekly', '{"weekdays":[1,8]}'), 'SC021 invalid_rule|weekdays'),
  (22,'weekly weekdays [1.5]', pg_temp.rule('weekly', '{"weekdays":[1.5]}'), 'SC021 invalid_rule|weekdays'),
  (23,'weekly weekdays ["1"]', pg_temp.rule('weekly', '{"weekdays":["1"]}'), 'SC021 invalid_rule|weekdays'),
  (24,'weekly weekdays [null]', pg_temp.rule('weekly', '{"weekdays":[null]}'), 'SC021 invalid_rule|weekdays'),
  (25,'weekly weekdays 3', pg_temp.rule('weekly', '{"weekdays":3}'), 'SC021 invalid_rule|weekdays'),
  (26,'weekly weekdays [99999999999]', pg_temp.rule('weekly', '{"weekdays":[99999999999]}'), 'SC021 invalid_rule|weekdays'),
  (27,'weekly weekdays [-1]', pg_temp.rule('weekly', '{"weekdays":[-1]}'), 'SC021 invalid_rule|weekdays'),
  (28,'daily with weekdays', pg_temp.rule('daily', '{"weekdays":[1]}'), 'SC021 invalid_rule|weekdays'),
  (29,'once with weekdays', pg_temp.rule('once', '{"weekdays":[1]}'), 'SC021 invalid_rule|weekdays'),
  (30,'anytime with weekdays', pg_temp.rule('anytime', '{"weekdays":[1]}'), 'SC021 invalid_rule|weekdays'),
  (31,'monthly with weekdays', pg_temp.rule('monthly', '{"month_day":2,"weekdays":[1]}'), 'SC021 invalid_rule|weekdays'),
  (32,'yearly with weekdays', pg_temp.rule('yearly', '{"month_day":2,"month":12,"weekdays":[1]}'), 'SC021 invalid_rule|weekdays'),
  (33,'monthly month_day 0', pg_temp.rule('monthly', '{"month_day":0}'), 'SC021 invalid_rule|month_day'),
  (34,'monthly month_day 32', pg_temp.rule('monthly', '{"month_day":32}'), 'SC021 invalid_rule|month_day'),
  (35,'monthly month_day 1.5', pg_temp.rule('monthly', '{"month_day":1.5}'), 'SC021 invalid_rule|month_day'),
  (36,'monthly month_day "2"', pg_temp.rule('monthly', '{"month_day":"2"}'), 'SC021 invalid_rule|month_day'),
  (37,'monthly month_day 99999999999', pg_temp.rule('monthly', '{"month_day":99999999999}'), 'SC021 invalid_rule|month_day'),
  (38,'monthly week_of_month 0', pg_temp.rule('monthly', '{"week_of_month":0,"weekday":3}'), 'SC021 invalid_rule|week_of_month'),
  (39,'monthly week_of_month 6', pg_temp.rule('monthly', '{"week_of_month":6,"weekday":3}'), 'SC021 invalid_rule|week_of_month'),
  (40,'monthly week_of_month -2', pg_temp.rule('monthly', '{"week_of_month":-2,"weekday":3}'), 'SC021 invalid_rule|week_of_month'),
  (41,'monthly week_of_month 1.5', pg_temp.rule('monthly', '{"week_of_month":1.5,"weekday":3}'), 'SC021 invalid_rule|week_of_month'),
  (42,'monthly week_of_month 99999999999', pg_temp.rule('monthly', '{"week_of_month":99999999999,"weekday":3}'), 'SC021 invalid_rule|week_of_month'),
  (43,'monthly weekday 0', pg_temp.rule('monthly', '{"week_of_month":1,"weekday":0}'), 'SC021 invalid_rule|weekday'),
  (44,'monthly weekday 8', pg_temp.rule('monthly', '{"week_of_month":1,"weekday":8}'), 'SC021 invalid_rule|weekday'),
  (45,'monthly weekday 99999999999', pg_temp.rule('monthly', '{"week_of_month":1,"weekday":99999999999}'), 'SC021 invalid_rule|weekday'),
  (46,'monthly both', pg_temp.rule('monthly', '{"month_day":2,"week_of_month":1,"weekday":3}'), 'SC021 invalid_rule|combination'),
  (47,'monthly neither', pg_temp.rule('monthly', '{}'), 'SC021 invalid_rule|combination'),
  (48,'monthly week_of_month only', pg_temp.rule('monthly', '{"week_of_month":1}'), 'SC021 invalid_rule|combination'),
  (49,'monthly weekday only', pg_temp.rule('monthly', '{"weekday":3}'), 'SC021 invalid_rule|combination'),
  (50,'yearly no month', pg_temp.rule('yearly', '{"month_day":2}'), 'SC021 invalid_rule|month'),
  (51,'yearly month 0', pg_temp.rule('yearly', '{"month_day":2,"month":0}'), 'SC021 invalid_rule|month'),
  (52,'yearly month 13', pg_temp.rule('yearly', '{"month_day":2,"month":13}'), 'SC021 invalid_rule|month'),
  (53,'yearly month 99999999999', pg_temp.rule('yearly', '{"month_day":2,"month":99999999999}'), 'SC021 invalid_rule|month'),
  (54,'yearly no month_day', pg_temp.rule('yearly', '{"month":12}'), 'SC021 invalid_rule|month_day'),
  (55,'yearly Apr 31', pg_temp.rule('yearly', '{"month":4,"month_day":31}'), 'SC021 invalid_rule|month_day'),
  (56,'yearly Feb 30', pg_temp.rule('yearly', '{"month":2,"month_day":30}'), 'SC021 invalid_rule|month_day'),
  (57,'daily with month', pg_temp.rule('daily', '{"month":12}'), 'SC021 invalid_rule|month'),
  (58,'once with month', pg_temp.rule('once', '{"month":12}'), 'SC021 invalid_rule|month'),
  (59,'anytime with month', pg_temp.rule('anytime', '{"month":12}'), 'SC021 invalid_rule|month'),
  (60,'weekly with month', pg_temp.rule('weekly', '{"weekdays":[1],"month":12}'), 'SC021 invalid_rule|month'),
  (61,'monthly with month', pg_temp.rule('monthly', '{"month_day":2,"month":12}'), 'SC021 invalid_rule|month'),
  (62,'start_date missing', (pg_temp.rule('daily', '{}')) - 'start_date', 'SC021 invalid_rule|start_date'),
  (63,'start_date null', pg_temp.rule('daily', '{"start_date":null}'), 'SC021 invalid_rule|start_date'),
  (64,'start_date "1999-12-31"', pg_temp.rule('daily', '{"start_date":"1999-12-31"}'), 'SC021 invalid_rule|start_date'),
  (65,'start_date "2100-01-01"', pg_temp.rule('daily', '{"start_date":"2100-01-01"}'), 'SC021 invalid_rule|start_date'),
  (66,'start_date "2026-02-30"', pg_temp.rule('daily', '{"start_date":"2026-02-30"}'), 'SC021 invalid_rule|start_date'),
  (67,'start_date "2026-1-1"', pg_temp.rule('daily', '{"start_date":"2026-1-1"}'), 'SC021 invalid_rule|start_date'),
  (68,'start_date "tomorrow"', pg_temp.rule('daily', '{"start_date":"tomorrow"}'), 'SC021 invalid_rule|start_date'),
  (69,'start_date 20261201', pg_temp.rule('daily', '{"start_date":20261201}'), 'SC021 invalid_rule|start_date'),
  (70,'start_date "2026-12-01T00:00:00"', pg_temp.rule('daily', '{"start_date":"2026-12-01T00:00:00"}'), 'SC021 invalid_rule|start_date'),
  (71,'until before start', pg_temp.rule('daily', '{"until":"2026-11-30"}'), 'SC021 invalid_rule|until'),
  (72,'until after 2099', pg_temp.rule('daily', '{"until":"2100-01-01"}'), 'SC021 invalid_rule|until'),
  (73,'until bad date', pg_temp.rule('daily', '{"until":"2027-02-30"}'), 'SC021 invalid_rule|until'),
  (74,'count 0', pg_temp.rule('daily', '{"count":0}'), 'SC021 invalid_rule|count'),
  (75,'count 1000', pg_temp.rule('daily', '{"count":1000}'), 'SC021 invalid_rule|count'),
  (76,'count -1', pg_temp.rule('daily', '{"count":-1}'), 'SC021 invalid_rule|count'),
  (77,'count 1.5', pg_temp.rule('daily', '{"count":1.5}'), 'SC021 invalid_rule|count'),
  (78,'until and count', pg_temp.rule('daily', '{"until":"2027-01-01","count":3}'), 'SC021 invalid_rule|combination'),
  (79,'once with until', pg_temp.rule('once', '{"until":"2027-01-01"}'), 'SC021 invalid_rule|until'),
  (80,'once with count', pg_temp.rule('once', '{"count":3}'), 'SC021 invalid_rule|count'),
  (81,'anytime with until', pg_temp.rule('anytime', '{"until":"2027-01-01"}'), 'SC021 invalid_rule|until'),
  (82,'anytime with count', pg_temp.rule('anytime', '{"count":3}'), 'SC021 invalid_rule|count'),
  (83,'unknown key', pg_temp.rule('daily', '{"byday":"MO"}'), 'SC021 invalid_rule|rule'),
  (84,'array rule', '[]'::jsonb, 'SC021 invalid_rule|rule'),
  (85,'string rule', '"daily"'::jsonb, 'SC021 invalid_rule|rule');
create temp table tbad(ord int, t text);
insert into tbad values
  (1,'24:00'),
  (2,'12:60'),
  (3,'12:30:00'),
  (4,'9:00'),
  (5,''),
  (6,'12:3'),
  (7,'１２:００'),
  (8,' 12:00'),
  (9,'12:00 ');
create temp table good(ord int, label text, rule jsonb);
insert into good values
  (1,'interval 99', pg_temp.rule('daily', '{"interval":99}')),
  (2,'count 1', pg_temp.rule('daily', '{"count":1}')),
  (3,'count 999', pg_temp.rule('daily', '{"count":999}')),
  (4,'until = start', pg_temp.rule('daily', '{"until":"2026-12-01"}')),
  (5,'week 5', pg_temp.rule('monthly', '{"week_of_month":5,"weekday":3}')),
  (6,'last week', pg_temp.rule('monthly', '{"week_of_month":-1,"weekday":7}')),
  (7,'month_day 31', pg_temp.rule('monthly', '{"month_day":31}')),
  (8,'Feb 29', pg_temp.rule('yearly', '{"month":2,"month_day":29}')),
  (9,'start 2000-01-01', pg_temp.rule('daily', '{"start_date":"2000-01-01"}')),
  (10,'start 2099-12-31', pg_temp.rule('daily', '{"start_date":"2099-12-31"}')),
  (11,'until 2099-12-31', pg_temp.rule('daily', '{"until":"2099-12-31"}')),
  (12,'weekdays all', pg_temp.rule('weekly', '{"weekdays":[7,6,5,4,3,2,1]}')),
  (13,'once', pg_temp.rule('once', '{}')),
  (14,'anytime', pg_temp.rule('anytime', '{}')),
  (15,'interval 1.0 is an integer', pg_temp.rule('daily', '{"interval":1.0}'));
create temp table tgood(ord int, t text);
insert into tgood values
  (1,'00:00'),
  (2,'23:59');

select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true);
-- 作成
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', rule, current_setting('t.m')::uuid[], null)) ->> 'err', want, 'AC3 create: ' || label) from bad order by ord;
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', pg_temp.rule('daily'), current_setting('t.m')::uuid[], t)) ->> 'err', 'SC022 invalid_time_of_day|time_of_day', 'AC3 create: time "' || t || '"') from tbad order by ord;
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC3 create: rejected rules write nothing');
-- 更新（同じ検査）
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.r')::uuid, 'もと', 'star', rule, current_setting('t.m')::uuid[], null)) ->> 'err', want, 'AC3 update: ' || label) from bad order by ord;
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.r')::uuid, 'もと', 'star', pg_temp.rule('daily'), current_setting('t.m')::uuid[], t)) ->> 'err', 'SC022 invalid_time_of_day|time_of_day', 'AC3 update: time "' || t || '"') from tbad order by ord;
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC3 update: rejected rules write nothing');
-- 境界の内側は通る
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', rule, current_setting('t.m')::uuid[], null)) ->> 'outcome', 'created', 'AC3 accepted: ' || label) from good order by ord;
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', pg_temp.rule('daily'), current_setting('t.m')::uuid[], t)) #>> '{routine,time_of_day}', t, 'AC3 accepted: time ' || t) from tgood order by ord;
-- 規則の null 引数は 22023
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', null, current_setting('t.m')::uuid[], null)) ->> 'err', '22023 invalid_argument', 'AC3: null rule');
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', 'null'::jsonb, current_setting('t.m')::uuid[], null)) ->> 'err', 'SC021 invalid_rule|rule', 'AC3: JSON null rule');
select * from finish();
rollback;
