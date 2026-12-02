-- 攻撃役の経路 1・2 の再現（QA の 1 回だけの確認。最後に rollback）。今の動きをそのまま書く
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

select plan(5);
select set_config('t.u', gen_random_uuid()::text, true);
select set_config('t.f', pg_temp.mk_family(current_setting('t.u'), 'QA11E')::text, true);
select set_config('t.m', (select id::text from public.members where family_id = current_setting('t.f')::uuid), true);
create function pg_temp.round(p_rule jsonb) returns text language plpgsql as $$
declare c jsonb; r text; a text; b text;
begin
  c := pg_temp.run(current_setting('t.u'), pg_temp.create_sql(current_setting('t.f')::uuid, gen_random_uuid(), 'x', 'star', p_rule, array[current_setting('t.m')::uuid], null));
  if c ? 'err' then return 'create ' || (c ->> 'err'); end if;
  r := c #>> '{routine,id}';
  a := pg_temp.run(current_setting('t.u'), format('select public.stamp(%L, %L, public.family_today(%L), %L)', r, current_setting('t.m'), current_setting('t.f'), gen_random_uuid())) ->> 'outcome';
  b := pg_temp.run(current_setting('t.u'), format('select public.archive_routine(%L)', r)) ->> 'outcome';
  return concat_ws(' ', 'stamp', a, 'archive', b);
end $$;
select is((select string_agg(distinct pg_temp.round(pg_temp.rule('daily', '{"start_date":"2026-01-01"}')), ',') from generate_series(1, 3)), 'stamp created archive archived', 'route 1: create, stamp, archive works three times on the same day');
select is((select energy_balance from public.family_state where family_id = current_setting('t.f')::uuid), 3, 'route 1: energy is 3 after three rounds');
select is((select count(*)::int from public.routines where family_id = current_setting('t.f')::uuid and archived_at is null), 0, 'route 1: no open routine remains');
select is(pg_temp.round(pg_temp.rule('once', '{"start_date":"2099-12-31"}')), 'stamp created archive archived', 'route 2: a routine that is not scheduled today can be stamped (E-012-be, D-128)');
select is((select energy_balance from public.family_state where family_id = current_setting('t.f')::uuid), 4, 'route 2: energy is 4');
select * from finish();
rollback;
