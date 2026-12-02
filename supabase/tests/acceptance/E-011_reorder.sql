-- E-011-be 受入（QA）条件 5: 並び替え（F-0804）。契約 D-204 (a)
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

select plan(41);
select set_config('t.d' || i, pg_temp.mine('d' || i, pg_temp.rule('daily')), true) from generate_series(1, 4) i;
select set_config('t.w' || i, pg_temp.mine('w' || i, pg_temp.rule('weekly', '{"weekdays":[1]}')), true) from generate_series(1, 2) i;
select set_config('t.x1', pg_temp.mk(current_setting('t.ux'), current_setting('t.fx'), 'x1', pg_temp.rule('daily'))::text, true);
create function pg_temp.ids(variadic p text[]) returns uuid[] language sql as $$ select array_agg(current_setting('t.' || x)::uuid order by o) from unnest(p) with ordinality u(x, o) $$;
create function pg_temp.titles(p_freq text) returns text language sql as $$
  select string_agg(title, ',' order by sort_order, id) from public.routines where family_id = current_setting('t.f')::uuid and freq = p_freq and archived_at is null $$;
select is(pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', current_setting('t.d4'))) ->> 'outcome', 'archived', 'setup: d4 is archived');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), 'daily', pg_temp.ids('d3','d1','d2'))) ->> 'outcome', 'reordered', 'AC5: reordered');
select is(pg_temp.titles('daily'), 'd3,d1,d2', 'AC5: the section follows the given order');
select is((select count(distinct sort_order)::int from public.routines where family_id = current_setting('t.f')::uuid and freq = 'daily' and archived_at is null), 3, 'AC5: positions do not overlap');
select is(pg_temp.titles('weekly'), 'w1,w2', 'AC5: the other section keeps its order');
select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true), set_config('t.snapx', pg_temp.snap(current_setting('t.fx')::uuid), true);
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), 'daily', pg_temp.ids('d3','d1','d2'))) ->> 'outcome', 'unchanged', 'AC5: resend is unchanged');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC5: resend writes nothing');

create temp table bad(ord int, label text, freq text, ids uuid[], want text);
insert into bad values
  (1, 'one missing', 'daily', pg_temp.ids('d3','d1'), 'SC026 stale_order'),
  (2, 'empty list', 'daily', '{}', 'SC026 stale_order'),
  (3, 'duplicate in place of one', 'daily', pg_temp.ids('d3','d1','d1'), 'SC026 stale_order'),
  (4, 'duplicate added', 'daily', pg_temp.ids('d3','d1','d2','d2'), 'SC026 stale_order'),
  (5, 'extra from another section', 'daily', pg_temp.ids('d3','d1','d2','w1'), 'SC026 stale_order'),
  (6, 'swapped with another section', 'daily', pg_temp.ids('d3','d1','w1'), 'SC026 stale_order'),
  (7, 'archived added', 'daily', pg_temp.ids('d3','d1','d2','d4'), 'SC026 stale_order'),
  (8, 'archived in place of one', 'daily', pg_temp.ids('d3','d1','d4'), 'SC026 stale_order'),
  (9, 'wrong section name', 'weekly', pg_temp.ids('d3','d1','d2'), 'SC026 stale_order'),
  (10, 'unknown section', 'irregular', pg_temp.ids('d3','d1','d2'), 'SC021 invalid_rule|freq'),
  (11, 'another family''s routine', 'daily', pg_temp.ids('d3','d1','d2','x1'), '42501 not_family_member|routine_not_in_family'),
  (12, 'id that does not exist', 'daily', pg_temp.ids('d3','d1') || gen_random_uuid(), '42501 not_family_member|routine_not_in_family'),
  (13, 'null in the list', 'daily', pg_temp.ids('d3','d1') || null::uuid, '22023 invalid_argument'),
  (14, 'null list', 'daily', null, '22023 invalid_argument'),
  (15, 'null section', null, pg_temp.ids('d3','d1','d2'), '22023 invalid_argument');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), freq, ids)) ->> 'err', want, 'AC5 rejected: ' || label) from bad order by ord;
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC5: rejected lists write nothing');
select is(pg_temp.snap(current_setting('t.fx')::uuid), current_setting('t.snapx'), 'AC5: the other family is untouched');

-- 6 区分すべてで並び替えられ、ほかの 5 区分は動かない
select pg_temp.mine(f || i, pg_temp.rule(f, e)) from generate_series(1, 2) i, (values ('monthly', '{"month_day":2}'::jsonb), ('yearly', '{"month":12,"month_day":2}'), ('once', '{}'), ('anytime', '{}')) v(f, e);
create function pg_temp.others(p_freq text) returns text language sql as $$
  select string_agg(id || ':' || sort_order, ',' order by id) from public.routines where family_id = current_setting('t.f')::uuid and freq <> p_freq $$;
create function pg_temp.reverse_check(p_freq text) returns text language plpgsql as $$
declare v_before text := pg_temp.others(p_freq); v_ids uuid[]; v_now uuid[]; v_out text;
begin
  select array_agg(id order by sort_order desc, id desc) into v_ids from public.routines
  where family_id = current_setting('t.f')::uuid and freq = p_freq and archived_at is null;
  v_out := coalesce(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(current_setting('t.f'), p_freq, v_ids)) ->> 'outcome', 'error');
  select array_agg(id order by sort_order, id) into v_now from public.routines
  where family_id = current_setting('t.f')::uuid and freq = p_freq and archived_at is null;
  return v_out || ' order=' || (v_now = v_ids) || ' others=' || (v_before = pg_temp.others(p_freq));
end $$;
select is(pg_temp.reverse_check(f), 'reordered order=true others=true', 'AC5: section ' || f || ' can be reversed alone')
from unnest(array['daily','weekly','monthly','yearly','once','anytime']) f;
-- 新しく作ったものは並び替えた後の最後
select is(pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'dn', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.f')), null)) ->> 'outcome', 'created', 'AC5: create after reorder');
select is(right(pg_temp.titles('daily'), 2), 'dn', 'AC5: the new one is last');
-- get_today の並びも同じ順
select is((select string_agg(r ->> 'title', ',' order by o) from jsonb_array_elements(pg_temp.run(current_setting('t.u'), pg_temp.today_sql(current_setting('t.f'), '2026-12-05 12:00+09')) -> 'rows') with ordinality x(r, o) where r ->> 'freq' = 'daily'),
  pg_temp.titles('daily'), 'AC5: get_today follows the same order');
-- 片づけたものは並び替えの対象にならず、残りだけで通る
select is(pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', current_setting('t.d1'))) ->> 'outcome', 'archived', 'AC5: archive d1');
select is(pg_temp.reverse_check('daily'), 'reordered order=true others=true', 'AC5: the rest of daily can be reordered without d1');
select is(position('d1' in pg_temp.titles('daily')), 0, 'AC5: d1 is out of the section');
-- 0 件の区分は空の一覧で unchanged
select is(pg_temp.run(current_setting('t.ux'), pg_temp.reorder_sql(current_setting('t.fx'), 'weekly', '{}')) ->> 'outcome', 'unchanged', 'AC5: an empty section accepts an empty list');
select is((select count(*)::int from public.routines where family_id = current_setting('t.fx')::uuid), 1, 'AC5: family X still has one routine');
select is(pg_temp.snap(current_setting('t.fx')::uuid), current_setting('t.snapx'), 'AC5: family X is unchanged');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(null, 'daily', '{}')) ->> 'err', '22023 invalid_argument', 'AC5: null family');
select is(pg_temp.run(current_setting('t.u'), pg_temp.reorder_sql(gen_random_uuid()::text, 'daily', '{}')) ->> 'err', '42501 not_family_member', 'AC5: unknown family');
select * from finish();
rollback;
