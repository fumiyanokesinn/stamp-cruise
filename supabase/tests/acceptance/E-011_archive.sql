-- E-011-be 受入（QA）条件 6: アーカイブ（F-0805）。契約 D-204 (a)・D-031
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

select set_config('t.u', gen_random_uuid()::text, true), set_config('t.ux', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11P', 1)::text, true),
       set_config('t.fx', pg_temp.mk_family(current_setting('t.ux'), 'QA11X', 1)::text, true);
create function pg_temp.members(p_family text) returns uuid[] language sql as $$
  select array_agg(id order by role, display_name) from public.members where family_id = p_family::uuid $$;
create function pg_temp.mk(p_user text, p_family text, p_title text, p_rule jsonb) returns uuid language sql as $$
  select (pg_temp.run(p_user, pg_temp.create_sql(p_family::uuid, gen_random_uuid(), p_title, 'star', p_rule, pg_temp.members(p_family), null)) #>> '{routine,id}')::uuid $$;
create function pg_temp.mine(p_title text, p_rule jsonb) returns text language sql as $$ select pg_temp.mk(current_setting('t.u'), current_setting('t.f'), p_title, p_rule)::text $$;
create function pg_temp.reorder_sql(p_family text, p_freq text, p_ids uuid[]) returns text language sql as $$
  select format('select public.reorder_routines(%L::uuid, %L, %L::uuid[])', p_family, p_freq, p_ids) $$;
create function pg_temp.today_sql(p_family text, p_at text) returns text language sql as $$
  select format('select public.get_today(%L::uuid, %L::timestamptz)', p_family, p_at) $$;

select plan(16);
select set_config('t.a', pg_temp.mine('A', pg_temp.rule('daily')), true), set_config('t.b', pg_temp.mine('B', pg_temp.rule('daily')), true);
insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
select current_setting('t.f')::uuid, current_setting('t.a')::uuid, (pg_temp.members(current_setting('t.f')))[2], date '2026-12-04', gen_random_uuid(), (pg_temp.members(current_setting('t.f')))[1];
insert into public.energy_ledger (family_id, amount, reason, ref_id) select family_id, 1, 'stamp', id from public.stamps where family_id = current_setting('t.f')::uuid;
update public.family_state set energy_balance = 1 where family_id = current_setting('t.f')::uuid;
create function pg_temp.titles() returns text language sql as $$
  select string_agg(r ->> 'title', ',' order by o) from jsonb_array_elements(pg_temp.run(current_setting('t.u'), pg_temp.today_sql(current_setting('t.f'), '2026-12-05 12:00+09')) -> 'rows') with ordinality x(r, o) $$;
create function pg_temp.game() returns text language sql as $$
  select concat_ws(E'\n', (select string_agg(s::text, E'\n' order by s.id) from public.stamps s where s.family_id = current_setting('t.f')::uuid),
    (select string_agg(l::text, E'\n' order by l.id) from public.energy_ledger l where l.family_id = current_setting('t.f')::uuid),
    (select s::text from public.family_state s where s.family_id = current_setting('t.f')::uuid)) $$;
create function pg_temp.archive(p_user text, p_id text) returns jsonb language sql as $$ select pg_temp.run(p_user, format('select public.archive_routine(%L)', p_id)) $$;
select set_config('t.game', pg_temp.game(), true);
select is(pg_temp.titles(), 'A,B', 'setup: both are on the list of the day');
select set_config('t.o', pg_temp.archive(current_setting('t.u'), current_setting('t.a'))::text, true);
select is(current_setting('t.o')::jsonb ->> 'outcome', 'archived', 'AC6: archived');
select isnt((select archived_at from public.routines where id = current_setting('t.a')::uuid), null, 'AC6: archived_at is set');
select isnt(current_setting('t.o')::jsonb #>> '{routine,archived_at}', null, 'AC6: archived_at is returned');
select is(pg_temp.titles(), 'B', 'AC6: it leaves the list of the day');
select is(pg_temp.game(), current_setting('t.game'), 'AC6: stamps, energy_ledger and family_state are unchanged');
select is((select count(*)::int from public.routine_assignees where routine_id = current_setting('t.a')::uuid), 2, 'AC6: assignees remain');
select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true);
select is(pg_temp.archive(current_setting('t.u'), current_setting('t.a')) ->> 'outcome', 'unchanged', 'AC6: resend is unchanged');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC6: resend does not touch archived_at');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), 'daily', array[current_setting('t.b'), current_setting('t.a')]::uuid[])) ->> 'err', 'SC026 stale_order', 'AC6: it cannot be in a reorder list');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), 'daily', array[current_setting('t.b')]::uuid[])) ->> 'outcome', 'unchanged', 'AC6: the reorder list is the rest');
select is(pg_temp.archive(current_setting('t.ux'), current_setting('t.b')) ->> 'err', '42501 not_family_member', 'AC6: another family cannot archive');
select is(pg_temp.archive(current_setting('t.u'), gen_random_uuid()::text) ->> 'err', '42501 not_family_member', 'AC6: unknown id looks the same as another family''s');
select is(pg_temp.archive(current_setting('t.u'), null) ->> 'err', '22023 invalid_argument', 'AC6: null id');
select is(pg_temp.titles(), 'B', 'AC6: B is still on the list');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC6: rejected calls write nothing');
select * from finish();
rollback;
