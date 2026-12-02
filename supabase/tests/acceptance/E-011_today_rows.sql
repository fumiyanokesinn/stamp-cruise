-- E-011-be 受入（QA）条件 11: 今日の予定の中身と順（F-0827）。契約 D-204 (c)・D-142・D-205 (5)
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

select plan(22);
select set_config('t.u', gen_random_uuid()::text, true), set_config('t.ux', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11T', 2)::text, true), set_config('t.fx', pg_temp.mk_family(current_setting('t.ux'), 'QA11TX', 1)::text, true);
-- メンバーの固定順は作成順: おとな → こども1 → こども2
update public.members set created_at = timestamptz '2026-01-01' + make_interval(secs => case display_name when 'おとな' then 3 when 'こども1' then 1 else 2 end) where family_id = current_setting('t.f')::uuid;
create function pg_temp.m(p_name text) returns uuid language sql as $$ select id from public.members where family_id = current_setting('t.f')::uuid and display_name = p_name $$;
create function pg_temp.mk(p_title text, p_rule jsonb, p_time text default null, p_people uuid[] default null) returns void language sql as $$
  select pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), p_title, 'star', p_rule, coalesce(p_people, array[pg_temp.m('おとな')]), p_time)) $$;
-- わざと区分の順でも時刻の順でもない順に作る。判定日は 2026-12-02（水）
select pg_temp.mk('once', pg_temp.rule('once', '{"start_date":"2026-12-02"}'));
select pg_temp.mk('any1', pg_temp.rule('anytime'), '07:00');
select pg_temp.mk('t0100', pg_temp.rule('daily'), '01:00');
select pg_temp.mk('t2330', pg_temp.rule('daily'), '23:30');
select pg_temp.mk('year', pg_temp.rule('yearly', '{"month":12,"month_day":2}'));
select pg_temp.mk('mon', pg_temp.rule('monthly', '{"month_day":2}'));
select pg_temp.mk('t0359', pg_temp.rule('weekly', '{"weekdays":[3]}'), '03:59');
select pg_temp.mk('t0400', pg_temp.rule('weekly', '{"weekdays":[3]}'), '04:00');
select pg_temp.mk('week', pg_temp.rule('weekly', '{"weekdays":[3]}'));
select pg_temp.mk('day1', pg_temp.rule('daily'));
select pg_temp.mk('day2', pg_temp.rule('daily'));
select pg_temp.mk('s-once', pg_temp.rule('once', '{"start_date":"2026-12-02"}'), '08:00');
select pg_temp.mk('s-week', pg_temp.rule('weekly', '{"weekdays":[3]}'), '08:00');
select pg_temp.mk('s-day', pg_temp.rule('daily'), '08:00', array[pg_temp.m('こども2'), pg_temp.m('おとな'), pg_temp.m('こども1')]);
select pg_temp.mk('any2', pg_temp.rule('anytime'));
select pg_temp.mk('not today', pg_temp.rule('weekly', '{"weekdays":[4]}'));
create function pg_temp.today(p_user text default current_setting('t.u'), p_family text default current_setting('t.f')) returns jsonb language sql as $$
  select pg_temp.run(p_user, format('select public.get_today(%L::uuid, %L::timestamptz)', p_family, '2026-12-02 12:00+09')) $$;
create function pg_temp.order_of() returns text language sql as $$ select string_agg(r ->> 'title', ' ' order by o) from jsonb_array_elements(pg_temp.today() -> 'rows') with ordinality x(r, o) $$;
create function pg_temp.row_of(p_title text) returns jsonb language sql as $$ select r from jsonb_array_elements(pg_temp.today() -> 'rows') x(r) where r ->> 'title' = p_title $$;
select is(pg_temp.today() ->> 'date', '2026-12-02', 'AC11: date');
select is(pg_temp.order_of(), 'day1 day2 week mon year once t0400 s-day s-week s-once t2330 t0100 t0359 any1 any2',
  'AC11: no time (day, week, month, year, once) -> by time (01:00 and 03:59 after 23:30, same time by section) -> anytime by position even with a time');
select is((select string_agg(r ->> 'section', ' ' order by o) from jsonb_array_elements(pg_temp.today() -> 'rows') with ordinality x(r, o)), 'scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled scheduled anytime anytime', 'AC11: sections');
select is(pg_temp.row_of('s-day') -> 'freq', '"daily"', 'AC11: freq on the row');
select is(pg_temp.row_of('s-day') ->> 'time_of_day', '08:00', 'AC11: time_of_day on the row');
select is(pg_temp.row_of('day1') -> 'time_of_day', 'null'::jsonb, 'AC11: no time is null');
select is((select array_agg(k order by k) from jsonb_object_keys(pg_temp.row_of('s-day')) k), array['assignees','freq','icon','routine_id','section','sort_order','time_of_day','title'], 'AC11: the row has exactly the contract keys');
-- 担当者はメンバーの固定順（created_at: こども1 → こども2 → おとな）。渡した順ではない
select is((select string_agg(a ->> 'member_id', ',' order by o) from jsonb_array_elements(pg_temp.row_of('s-day') -> 'assignees') with ordinality x(a, o)),
  concat_ws(',', pg_temp.m('こども1'), pg_temp.m('こども2'), pg_temp.m('おとな')), 'AC11: assignees are in the fixed order of members');
select is((select count(*)::int from jsonb_array_elements(pg_temp.row_of('s-day') -> 'assignees') x(a) where a ->> 'stamp_id' is null), 3, 'AC11: no stamp yet');
-- 並び替えると並びに反映される
select is((select pg_temp.run(current_setting('t.u'), format('select public.reorder_routines(%L::uuid, %L, %L::uuid[])', current_setting('t.f'), 'daily',
  (select array_agg(id order by sort_order desc) from public.routines where family_id = current_setting('t.f')::uuid and freq = 'daily'))) ->> 'outcome'), 'reordered', 'AC11: reverse the daily section');
select is(pg_temp.order_of(), 'day2 day1 week mon year once t0400 s-day s-week s-once t2330 t0100 t0359 any1 any2', 'AC11: the order inside a section follows the position');
-- 押印: 今日の押印だけ stamp id を返し、昨日のものは出さない
insert into public.stamps (id, family_id, routine_id, member_id, date, client_id, created_by)
select v.id::uuid, current_setting('t.f')::uuid, r.id, pg_temp.m('こども1'), v.d::date, gen_random_uuid(), pg_temp.m('おとな')
from public.routines r, (values ('aaaaaaaa-0000-4000-8000-00000000e011', '2026-12-02'), ('aaaaaaaa-0000-4000-8000-00000000e012', '2026-12-01')) v(id, d) where r.family_id = current_setting('t.f')::uuid and r.title = 's-day';
select is((select a ->> 'stamp_id' from jsonb_array_elements(pg_temp.row_of('s-day') -> 'assignees') x(a) where a ->> 'member_id' = pg_temp.m('こども1')::text), 'aaaaaaaa-0000-4000-8000-00000000e011', 'AC11: the stamp of today is returned');
select is((select string_agg(coalesce(a ->> 'stamp_id', '-'), ',' order by o) from jsonb_array_elements(pg_temp.row_of('s-day') -> 'assignees') with ordinality x(a, o)), 'aaaaaaaa-0000-4000-8000-00000000e011,-,-', 'AC11: the others have none');
-- 別家族の行・押印を含まない
select pg_temp.run(current_setting('t.ux'), pg_temp.create_sql(current_setting('t.fx')::uuid, gen_random_uuid(), 'x-only', 'star', pg_temp.rule('daily'), (select array_agg(id) from public.members where family_id = current_setting('t.fx')::uuid), null));
select is((select count(*)::int from jsonb_array_elements(pg_temp.today() -> 'rows') x(r) where r ->> 'title' = 'x-only'), 0, 'AC11: no row of another family');
select is((select string_agg(r ->> 'title', ',') from jsonb_array_elements(pg_temp.today(current_setting('t.ux'), current_setting('t.fx')) -> 'rows') x(r)), 'x-only', 'AC11: the other family sees only its own');
-- 00:00 は 0 時開始の家族で最初、04:00 開始の家族で 23:59 の後
select is(pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', (select id from public.routines where family_id = current_setting('t.f')::uuid and title = 't0359'))) ->> 'outcome', 'archived', 'AC11: setup');
select pg_temp.mk('t0000', pg_temp.rule('daily'), '00:00');
select is(pg_temp.order_of(), 'day2 day1 week mon year once t0400 s-day s-week s-once t2330 t0000 t0100 any1 any2', 'AC11: 00:00 sits after 23:30 when the day starts at 4');
update public.families set day_start_hour = 0 where id = current_setting('t.f')::uuid;
select is(pg_temp.order_of(), 'day2 day1 week mon year once t0000 t0100 t0400 s-day s-week s-once t2330 any1 any2', 'AC11: with a day starting at 0, times run from 00:00');
update public.families set day_start_hour = 4 where id = current_setting('t.f')::uuid;
-- 同じ日付なら何度呼んでも同じ
select is(pg_temp.today(), pg_temp.today(), 'AC11: calling twice gives the same result');
select is((select string_agg(r ->> 'title', ',' order by o) from jsonb_array_elements(pg_temp.today() -> 'rows') with ordinality x(r, o) where r ->> 'section' = 'anytime'), 'any1,any2', 'AC11: anytime is ordered by position even with a time');
select is((select count(*)::int from jsonb_array_elements(pg_temp.today() -> 'rows') x(r) where r ->> 'title' = 'not today'), 0, 'AC11: not scheduled today');
select is(pg_temp.run(current_setting('t.u'), format('select public.get_today(%L::uuid)', current_setting('t.f'))) ->> 'err', null, 'AC11: p_at can be left out');
select * from finish();
rollback;
