-- E-011-be 受入（QA）条件 4: 更新（F-0823）。契約 D-204 (a)・D-031・D-041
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

select plan(27);
select set_config('t.u', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11U', 2)::text, true);
create temp table m as select row_number() over (order by role, display_name) as n, id from public.members where family_id = current_setting('t.f')::uuid;
create function pg_temp.mm(variadic p int[]) returns uuid[] language sql as $$ select array_agg(id order by n) from m where n = any (p) $$;
create function pg_temp.mk(p_title text, p_rule jsonb) returns uuid language sql as $$
  select (pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), p_title, 'star', p_rule, pg_temp.mm(1, 2), '08:00')) #>> '{routine,id}')::uuid;
$$;
select set_config('t.a', pg_temp.mk('A', pg_temp.rule('daily'))::text, true), set_config('t.b', pg_temp.mk('B', pg_temp.rule('daily'))::text, true),
       set_config('t.c', pg_temp.mk('C', pg_temp.rule('daily'))::text, true), set_config('t.w', pg_temp.mk('W', pg_temp.rule('weekly', '{"weekdays":[1]}'))::text, true);
-- 押印と台帳のある状態（m2 が A を 3 日ぶん押した形）
insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
select current_setting('t.f')::uuid, current_setting('t.a')::uuid, (pg_temp.mm(2))[1], d::date, gen_random_uuid(), (pg_temp.mm(1))[1]
from generate_series(date '2026-11-29', date '2026-12-01', interval '1 day') d;
insert into public.energy_ledger (family_id, amount, reason, ref_id) select family_id, 1, 'stamp', id from public.stamps where family_id = current_setting('t.f')::uuid;
update public.family_state set energy_balance = 3 where family_id = current_setting('t.f')::uuid;
create function pg_temp.game() returns text language sql as $$
  select concat_ws(E'\n', (select string_agg(s::text, E'\n' order by s.id) from public.stamps s where s.family_id = current_setting('t.f')::uuid),
    (select string_agg(l::text, E'\n' order by l.id) from public.energy_ledger l where l.family_id = current_setting('t.f')::uuid),
    (select s::text from public.family_state s where s.family_id = current_setting('t.f')::uuid)) $$;
select is((select count(*)::int from public.stamps where family_id = current_setting('t.f')::uuid), 3, 'setup: 3 stamps');
select set_config('t.game', pg_temp.game(), true);

-- まとめて変える。freq を変えると新しい区分（weekly）の最後
select set_config('t.o', pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.a')::uuid, '　新A ', 'moon', pg_temp.rule('weekly', '{"weekdays":[3],"interval":2}'), pg_temp.mm(1, 3), null))::text, true);
select is(current_setting('t.o')::jsonb ->> 'outcome', 'updated', 'AC4: updated');
select is(current_setting('t.o')::jsonb #>> '{routine,title}', '新A', 'AC4: title');
select is(current_setting('t.o')::jsonb #>> '{routine,icon}', 'moon', 'AC4: icon');
select is(current_setting('t.o')::jsonb #>> '{routine,freq}', 'weekly', 'AC4: freq');
select is(current_setting('t.o')::jsonb #>> '{routine,rule,interval}', '2', 'AC4: interval');
select is(current_setting('t.o')::jsonb #>> '{routine,time_of_day}', null, 'AC4: time cleared when omitted');
select is((select array_agg(member_id order by member_id) from public.routine_assignees where routine_id = current_setting('t.a')::uuid),
  (select array_agg(id order by id) from m where n in (1, 3)), 'AC4: assignees become exactly the given set');
select is((select sort_order from public.routines where id = current_setting('t.a')::uuid), 2, 'AC4: new freq puts it last in weekly');
select is((select string_agg(sort_order::text, ',' order by title) from public.routines where id in (current_setting('t.b')::uuid, current_setting('t.c')::uuid)), '2,3', 'AC4: the old section keeps its order');
select is((select sort_order from public.routines where id = current_setting('t.w')::uuid), 1, 'AC4: the other weekly row keeps its order');
select is(pg_temp.game(), current_setting('t.game'), 'AC4: stamps, energy_ledger and family_state are unchanged after removing the stamped assignee and changing the rule');
-- 再送
select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true);
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.a')::uuid, '新A', 'moon', pg_temp.rule('weekly', '{"weekdays":[3],"interval":2,"month":null}'), pg_temp.mm(3, 1), null)) ->> 'outcome', 'unchanged', 'AC4: resend is unchanged');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC4: resend changes no row');
-- freq は同じで規則だけ変える → 並びはそのまま
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily', '{"interval":3}'), pg_temp.mm(1, 2), '08:00')) #>> '{routine,sort_order}', '2', 'AC4: same freq keeps the order');
-- 担当者だけ・時間帯だけ
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily', '{"interval":3}'), pg_temp.mm(2), '08:00')) ->> 'outcome', 'updated', 'AC4: assignees only');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily', '{"interval":3}'), pg_temp.mm(2), '08:01')) ->> 'outcome', 'updated', 'AC4: time only');
select is((select count(*)::int from public.routine_assignees where routine_id = current_setting('t.b')::uuid), 1, 'AC4: one assignee left');
-- 不正な更新は何も書かない
select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true);
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, '', 'star', pg_temp.rule('daily'), pg_temp.mm(1), null)) ->> 'err', 'SC020 invalid_routine|title', 'AC4: bad title');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'S', pg_temp.rule('daily'), pg_temp.mm(1), null)) ->> 'err', 'SC020 invalid_routine|icon', 'AC4: bad icon');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily'), '{}', null)) ->> 'err', 'SC023 invalid_assignees|empty', 'AC4: no assignee');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily'), pg_temp.mm(1) || pg_temp.mm(1), null)) ->> 'err', 'SC023 invalid_assignees|duplicate', 'AC4: duplicate assignee');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily'), array[gen_random_uuid()], null)) ->> 'err', '42501 not_family_member|assignee_not_in_family', 'AC4: unknown assignee');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.b')::uuid, 'B', 'star', pg_temp.rule('daily'), array[null]::uuid[], null)) ->> 'err', '22023 invalid_argument', 'AC4: null assignee');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC4: rejected updates write nothing');
-- アーカイブ済み
select is(pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', current_setting('t.c'))) ->> 'outcome', 'archived', 'setup: archive C');
select is(pg_temp.run(current_setting('t.u'), pg_temp.update_sql(current_setting('t.c')::uuid, 'C2', 'star', pg_temp.rule('daily'), pg_temp.mm(1), null)) ->> 'err', 'SC025 routine_archived', 'AC4: an archived routine cannot be updated');
select * from finish();
rollback;
