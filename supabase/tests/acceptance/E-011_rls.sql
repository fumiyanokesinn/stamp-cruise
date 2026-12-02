-- E-011-be 受入（QA）条件 7・15: 権限と直接書き込みの拒否（F-0806・F-0810）。契約 D-204 (d)・D-200 の権限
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

select plan(84);
select set_config('t.a', pg_temp.mine('A', pg_temp.rule('daily')), true),
       set_config('t.x', pg_temp.mk(current_setting('t.ux'), current_setting('t.fx'), 'X', pg_temp.rule('daily'))::text, true),
       set_config('t.nobody', gen_random_uuid()::text, true), set_config('t.ca', gen_random_uuid()::text, true);
insert into auth.users (id, email) values (current_setting('t.nobody')::uuid, 'qa11-nobody-' || current_setting('t.nobody') || '@example.test');
select set_config('t.snap', pg_temp.snap(current_setting('t.f')::uuid), true), set_config('t.snapx', pg_temp.snap(current_setting('t.fx')::uuid), true);

-- 呼び出し 5 種（家族 A のものを指す）。自分の家族の id と相手のメンバーを混ぜた形も入れる
create temp table calls(ord int, label text, sql text);
insert into calls values
  (1, 'create in A', pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.f')), null)),
  (2, 'update A''s routine', pg_temp.update_sql(current_setting('t.a')::uuid, 'x', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.f')), null)),
  (3, 'reorder A', pg_temp.reorder_sql(current_setting('t.f'), 'daily', array[current_setting('t.a')]::uuid[])),
  (4, 'archive A''s routine', format('select public.archive_routine(%L)', current_setting('t.a'))),
  (5, 'get_today of A', pg_temp.today_sql(current_setting('t.f'), '2026-12-05 12:00+09'));
select is(pg_temp.run(current_setting('t.ux'), sql) ->> 'err', '42501 not_family_member', 'AC7 other family: ' || label) from calls order by ord;
select is(pg_temp.run(current_setting('t.nobody'), sql) ->> 'err', '42501 not_family_member', 'AC7 user without a family: ' || label) from calls order by ord;
select matches(pg_temp.run(null, sql) ->> 'err', '^42501 permission denied for function', 'AC7 anon: ' || label) from calls order by ord;
-- 自分の家族に、相手のメンバー・相手のルーティンを混ぜる
select is(pg_temp.run(current_setting('t.ux'), pg_temp.create_sql(current_setting('t.fx')::uuid, gen_random_uuid(), 'x', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.f')), null)) ->> 'err', '42501 not_family_member|assignee_not_in_family', 'AC7: create own routine with A''s members');
select is(pg_temp.run(current_setting('t.ux'), pg_temp.update_sql(current_setting('t.x')::uuid, 'X', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.fx')) || pg_temp.members(current_setting('t.f')), null)) ->> 'err', '42501 not_family_member|assignee_not_in_family', 'AC7: update own routine with A''s members');
select is(pg_temp.run(current_setting('t.ux'), pg_temp.reorder_sql(current_setting('t.fx'), 'daily', array[current_setting('t.x'), current_setting('t.a')]::uuid[])) ->> 'err', '42501 not_family_member|routine_not_in_family', 'AC7: reorder own section with A''s routine');
select is(pg_temp.run(current_setting('t.ux'), pg_temp.reorder_sql(current_setting('t.fx'), 'daily', array[current_setting('t.a')]::uuid[])) ->> 'err', '42501 not_family_member|routine_not_in_family', 'AC7: reorder own section with A''s routine only');
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC7: family A is unchanged');
select is(pg_temp.snap(current_setting('t.fx')::uuid), current_setting('t.snapx'), 'AC7: family X is unchanged');
-- 正しい相手なら通る（権限の検査が常に落ちるのではない）
select is(pg_temp.run(current_setting('t.u'), pg_temp.today_sql(current_setting('t.f'), '2026-12-05 12:00+09')) ->> 'date', '2026-12-05', 'AC7: the owner can read today');
-- 他家族の行が在るかどうかを教えない: 在る id と無い id で同じエラー
select is(pg_temp.run(current_setting('t.ux'), format('select public.archive_routine(%L)', current_setting('t.a'))),
  pg_temp.run(current_setting('t.ux'), format('select public.archive_routine(%L)', gen_random_uuid())), 'AC7: existing and missing ids give the same error (archive)');
select is(pg_temp.run(current_setting('t.ux'), pg_temp.update_sql(current_setting('t.a')::uuid, 'x', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.fx')), null)),
  pg_temp.run(current_setting('t.ux'), pg_temp.update_sql(gen_random_uuid(), 'x', 'star', pg_temp.rule('daily'), pg_temp.members(current_setting('t.fx')), null)), 'AC7: same error (update)');

-- 公開の関数と権限: 5 つは security definer・search_path 空・anon/public は実行不可・authenticated は可
select is((select p.prosecdef || ' ' || (p.proconfig @> array['search_path=""']) || ' ' || has_function_privilege('anon', p.oid, 'execute') || ' ' || has_function_privilege('authenticated', p.oid, 'execute')
  || ' ' || exists (select 1 from aclexplode(p.proacl) x where x.grantee = 0)), 'true true false true false', 'AC7 grants: ' || f)
from unnest(array['create_routine','update_routine','reorder_routines','archive_routine','get_today']) f
join pg_proc p on p.proname = f and p.pronamespace = 'public'::regnamespace;
-- private の関数は API のロールから実行できない
select is(count(*)::int, 0, 'AC7: no function in private is executable by anon or authenticated')
from pg_proc p where p.pronamespace = 'private'::regnamespace and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'));
select is(has_schema_privilege(r, 'private', 'usage'), false, 'AC7: ' || r || ' has no usage on private') from unnest(array['anon','authenticated']) r;
select is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f), 1, 'AC7: only one overload of ' || f)
from unnest(array['create_routine','update_routine','reorder_routines','archive_routine','get_today']) f;

-- 条件 15: 直接書き込みの拒否（自分の家族の行でも）。7 テーブル × 3 操作 × 2 ロール
create temp table t7(tab text);
insert into t7 values ('families'),('members'),('routines'),('routine_assignees'),('stamps'),('energy_ledger'),('family_state');
create temp table ops(op text, tmpl text);
insert into ops values ('insert', 'insert into public.%I default values'), ('update', 'update public.%I set family_id = family_id'), ('delete', 'delete from public.%I');
select matches(pg_temp.run(who, format(replace(tmpl, 'set family_id = family_id', 'set ' || case when tab = 'families' then 'name = name' else 'family_id = family_id' end), tab)) ->> 'err',
  '^42501 permission denied for table ' || tab, 'AC15: ' || coalesce(case when who is not null then 'authenticated' end, 'anon') || ' cannot ' || op || ' ' || tab)
from t7, ops, (values (current_setting('t.u')), (null)) w(who) order by tab, op, who;
select is(pg_temp.snap(current_setting('t.f')::uuid), current_setting('t.snap'), 'AC15: nothing was written');
-- 読み取りは自分の家族だけ
select is(pg_temp.run(current_setting('t.u'), format('select jsonb_build_object(%L, count(*) filter (where family_id = %L), %L, count(*) filter (where family_id <> %L)) from public.%I', 'own', current_setting('t.f'), 'other', current_setting('t.f'), tab)),
  jsonb_build_object('own', n, 'other', 0), 'AC15: ' || tab || ' shows only own family') from (values ('routines', 1), ('routine_assignees', 2)) v(tab, n);
select is(pg_temp.run(null, 'select to_jsonb(count(*)) from public.' || tab), '0'::jsonb, 'AC15: anon sees no rows in ' || tab) from unnest(array['routines','routine_assignees']) tab;
select * from finish();
rollback;
