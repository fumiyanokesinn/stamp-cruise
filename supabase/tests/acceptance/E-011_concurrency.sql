-- E-011-be 受入（QA）条件 14: 2 接続の同時編集（F-0809）。D-201 (3) の例外（自動コミットで作り、最後に dblink から消して残りが 0 であることを確かめる）
-- 重なりは「門」で強制する: 第 3 接続が family_state を FOR UPDATE で持ったまま A・B を非同期に送り、両方が待ちに入ったことを確かめてから開ける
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

select plan(26);
create extension if not exists dblink with schema extensions;
select set_config('t.conn', format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);
select dblink_connect(n, current_setting('t.conn')) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) n;
select set_config('t.' || k, gen_random_uuid()::text, true) from unnest(array['f1','f2','f3','u1','u2','u3','u4','u5','u6','k1','k2','k3','k4','r2','r3a','r3b']) k;
-- 準備: f1 は未アーカイブ 49 件、f2 は更新用の 1 件、f3 は weekly 2 件。各家族に大人 2 人（u1・u2 / u3・u4 / u5・u6）と子ども 2 人ぶんの id
select dblink_exec('qa_admin', format($s$
  insert into auth.users (id, email) select x, 'qa11-' || x || '@example.test' from unnest(array[%1$L,%2$L,%3$L,%4$L,%5$L,%6$L]::uuid[]) x;
  insert into public.families (id, name) values (%7$L, 'QA E-011 concurrency 1'), (%8$L, 'QA E-011 concurrency 2'), (%9$L, 'QA E-011 concurrency 3');
  insert into public.members (family_id, user_id, display_name, icon, role) values
    (%7$L, %1$L, 'a', 'preset1', 'adult'), (%7$L, %2$L, 'b', 'preset2', 'adult'), (%8$L, %3$L, 'a', 'preset1', 'adult'), (%8$L, %4$L, 'b', 'preset2', 'adult'),
    (%9$L, %5$L, 'a', 'preset1', 'adult'), (%9$L, %6$L, 'b', 'preset2', 'adult');
  insert into public.members (id, family_id, display_name, icon, role) values (%10$L, %8$L, 'c', 'preset3', 'child'), (%11$L, %8$L, 'd', 'preset3', 'child');
  insert into public.routines (family_id, title, icon, sort_order) select %7$L, 'filler ' || i, 'star', i from generate_series(1, 49) i;
  insert into public.routines (id, family_id, title, icon, sort_order) values (%12$L, %8$L, 'shared', 'star', 1);
  insert into public.routine_assignees (family_id, routine_id, member_id) select %8$L, %12$L, id from public.members where family_id = %8$L and role = 'adult';
  insert into public.routines (id, family_id, title, icon, sort_order, rule) select x, %9$L, 'w', 'star', o, '{"freq":"weekly","interval":1,"weekdays":[1],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-01","until":null,"count":null}' from (values (%13$L::uuid, 1), (%14$L::uuid, 2)) v(x, o);
$s$, current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'), current_setting('t.u4'), current_setting('t.u5'), current_setting('t.u6'),
  current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3'), current_setting('t.k1'), current_setting('t.k2'), current_setting('t.r2'), current_setting('t.r3a'), current_setting('t.r3b')));
select dblink_exec(c, 'set lock_timeout = 15000'), dblink_exec(c, 'set statement_timeout = 20000'), dblink_exec(c, 'set role authenticated') from unnest(array['qa_a', 'qa_b']) c;
select set_config('t.pid_a', p::text, true) from dblink('qa_a', 'select pg_backend_pid()') t(p int);
select set_config('t.pid_b', p::text, true) from dblink('qa_b', 'select pg_backend_pid()') t(p int);

create function pg_temp.login(c text, uid text) returns text language sql as $$
  select v from dblink(c, format('select set_config(''request.jwt.claims'', %L, false)', json_build_object('sub', uid, 'role', 'authenticated')::text)) t(v text) $$;
create function pg_temp.take(c text) returns text language plpgsql as $$
declare v text; e text;
begin
  select r into v from dblink_get_result(c, false) t(r text);
  e := dblink_error_message(c);
  perform 1 from dblink_get_result(c, false) t(r text);
  return case when v is not null then v::jsonb ->> 'outcome' else 'ERROR ' || coalesce(substring(e from 'ERROR:\s+(\w+)'), e) end;
end $$;
create function pg_temp.both_waiting() returns boolean language plpgsql as $$
begin
  for i in 1..200 loop
    if cardinality(pg_blocking_pids(current_setting('t.pid_a')::int)) > 0 and cardinality(pg_blocking_pids(current_setting('t.pid_b')::int)) > 0 then return true; end if;
    perform pg_sleep(0.05);
  end loop;
  return false;
end $$;
create function pg_temp.gate(f text) returns void language plpgsql as $$
begin
  perform dblink_exec('qa_gate', 'begin');
  perform * from dblink('qa_gate', format('select family_id::text from public.family_state where family_id = %L for update', f)) t(x text);
end $$;
create function pg_temp.admin(q text) returns text language sql as $$ select r from dblink('qa_admin', q) t(r text) $$;
create function pg_temp.race(sa text, sb text, f text) returns text language plpgsql as $$
declare w boolean; ra text; rb text;
begin
  perform pg_temp.gate(f);
  perform dblink_send_query('qa_a', sa), dblink_send_query('qa_b', sb);
  w := pg_temp.both_waiting();
  perform dblink_exec('qa_gate', 'commit');
  ra := pg_temp.take('qa_a'); rb := pg_temp.take('qa_b');
  return 'waiting=' || w || ' ' || (select string_agg(x, ',' order by x collate "C") from unnest(array[ra, rb]) x);
end $$;
create function pg_temp.create_one(f text, c uuid, rule text, who text) returns text language sql as $$
  select format('select public.create_routine(%L::uuid, %L::uuid, %L, %L, %L::jsonb, array(select id from public.members where family_id = %L and display_name = %L))::text', f, c, 'new', 'star', rule, f, who) $$;

-- 上限: 49 件の家族に 2 接続から同時に作成
select pg_temp.login('qa_a', current_setting('t.u1')), pg_temp.login('qa_b', current_setting('t.u2'));
select is(pg_temp.admin(format('select count(*)::text from public.routines where family_id = %L and archived_at is null', current_setting('t.f1'))), '49', 'AC14 limit: 49 open routines');
select is(pg_temp.race(pg_temp.create_one(current_setting('t.f1'), gen_random_uuid(), '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'a'),
  pg_temp.create_one(current_setting('t.f1'), gen_random_uuid(), '{"freq":"weekly","interval":1,"weekdays":[1],"start_date":"2026-12-01"}', 'b'), current_setting('t.f1')), 'waiting=true ERROR routine_limit,created', 'AC14 limit: one is created and the other hits the limit');
select is(pg_temp.admin(format('select count(*)::text from public.routines where family_id = %L and archived_at is null', current_setting('t.f1'))), '50', 'AC14 limit: exactly 50, not 51');
select is(pg_temp.admin(format('select count(*)::text from public.routine_assignees a join public.routines r on r.id = a.routine_id where r.family_id = %L and r.title = %L', current_setting('t.f1'), 'new')), '1', 'AC14 limit: the losing call left no assignee');
-- 門なしの競争: もう 1 件だけ空けて 2 接続
select is(pg_temp.admin(format('with d as (update public.routines set archived_at = now() where id = (select id from public.routines where family_id = %L and archived_at is null order by id limit 1) returning 1) select count(*)::text from d', current_setting('t.f1'))), '1', 'AC14 limit: room for one again');
select dblink_send_query('qa_a', pg_temp.create_one(current_setting('t.f1'), gen_random_uuid(), '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'a')),
       dblink_send_query('qa_b', pg_temp.create_one(current_setting('t.f1'), gen_random_uuid(), '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'b'));
select set_config('t.ra', pg_temp.take('qa_a'), true), set_config('t.rb', pg_temp.take('qa_b'), true);
select is((select string_agg(x, ',' order by x collate "C") from unnest(array[current_setting('t.ra'), current_setting('t.rb')]) x), 'ERROR routine_limit,created', 'AC14 limit: same without the gate');
select is(pg_temp.admin(format('select count(*)::text from public.routines where family_id = %L and archived_at is null', current_setting('t.f1'))), '50', 'AC14 limit: still 50');
-- 同じ client_id を 2 接続から同時に: 1 件だけ
select is(pg_temp.admin(format('with d as (update public.routines set archived_at = now() where id = (select id from public.routines where family_id = %L and archived_at is null order by id limit 1) returning 1) select count(*)::text from d', current_setting('t.f1'))), '1', 'AC14 same client_id: room for one');
select set_config('t.cid', gen_random_uuid()::text, true);
select is(pg_temp.race(pg_temp.create_one(current_setting('t.f1'), current_setting('t.cid')::uuid, '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'a'),
  pg_temp.create_one(current_setting('t.f1'), current_setting('t.cid')::uuid, '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'a'), current_setting('t.f1')), 'waiting=true created,replayed', 'AC14: the same client_id from two connections makes one routine');
select is(pg_temp.admin(format('select count(*)::text from public.routines where client_id = %L', current_setting('t.cid'))), '1', 'AC14: one row for the client_id');

-- 同じルーティンを別の担当者・別の規則で同時に更新: どちらか一方にそろう
select pg_temp.login('qa_a', current_setting('t.u3')), pg_temp.login('qa_b', current_setting('t.u4'));
create function pg_temp.up(rule text, who text, title text) returns text language sql as $$
  select format('select public.update_routine(%L::uuid, %L, %L, %L::jsonb, array(select id from public.members where family_id = %L and display_name = any (string_to_array(%L, '','') )))::text',
    current_setting('t.r2'), title, 'star', rule, current_setting('t.f2'), who) $$;
select is(pg_temp.race(pg_temp.up('{"freq":"weekly","interval":2,"weekdays":[1],"start_date":"2026-12-01"}', 'a,c', 'AA'),
  pg_temp.up('{"freq":"monthly","interval":1,"month_day":31,"start_date":"2026-12-02"}', 'b,d', 'BB'), current_setting('t.f2')), 'waiting=true updated,updated', 'AC14 update: both calls are processed one after the other');
select is((select pg_temp.admin(format($$select r.title || ' ' || r.freq || ' ' || (r.rule ->> 'start_date') || ' ' || (select string_agg(m.display_name, '' order by m.display_name) from public.routine_assignees a join public.members m on m.id = a.member_id where a.routine_id = r.id) from public.routines r where r.id = %L$$, current_setting('t.r2')))
  ) in ('AA weekly 2026-12-01 ac', 'BB monthly 2026-12-02 bd'), true, 'AC14 update: rule, title and assignees all come from the same call');
select is(pg_temp.admin(format('select count(*)::text from public.routine_assignees where routine_id = %L', current_setting('t.r2'))), '2', 'AC14 update: two assignees, not four');
-- 同じ値を同時に: 1 回だけ updated、もう一方は unchanged
select is(pg_temp.race(pg_temp.up('{"freq":"daily","interval":5,"start_date":"2026-12-01"}', 'a,d', 'CC'), pg_temp.up('{"freq":"daily","interval":5,"start_date":"2026-12-01"}', 'a,d', 'CC'), current_setting('t.f2')), 'waiting=true unchanged,updated', 'AC14 update: the same values at once give one change');
-- 更新とアーカイブを同時に: アーカイブ後の更新は拒否され、混ざらない
select is((select pg_temp.race(pg_temp.up('{"freq":"daily","interval":6,"start_date":"2026-12-01"}', 'a', 'DD'), format('select public.archive_routine(%L)::text', current_setting('t.r2')), current_setting('t.f2'))) in ('waiting=true archived,updated', 'waiting=true ERROR routine_archived,archived'), true, 'AC14: update and archive at once end in one of the two orders');
select is(pg_temp.admin(format('select (archived_at is not null)::text from public.routines where id = %L', current_setting('t.r2'))), 'true', 'AC14: the routine is archived in the end');

-- 並び替えと作成を同時に: 区分の中の並びが重ならない（どちらの順でも）
select pg_temp.login('qa_a', current_setting('t.u5')), pg_temp.login('qa_b', current_setting('t.u6'));
select is((select pg_temp.race(format('select public.reorder_routines(%L::uuid, %L, array[%L, %L]::uuid[])::text', current_setting('t.f3'), 'weekly', current_setting('t.r3b'), current_setting('t.r3a')),
  pg_temp.create_one(current_setting('t.f3'), gen_random_uuid(), '{"freq":"weekly","interval":1,"weekdays":[2],"start_date":"2026-12-01"}', 'b'), current_setting('t.f3'))) in ('waiting=true created,reordered', 'waiting=true ERROR stale_order,created'), true, 'AC14 order: reorder and create at once end in one of the two orders');
select is(pg_temp.admin(format('select count(distinct sort_order)::text || ''/'' || count(*)::text from public.routines where family_id = %L and freq = %L and archived_at is null', current_setting('t.f3'), 'weekly')), '3/3', 'AC14 order: positions do not overlap');
-- 2 つの並び替えを同時に: どちらか一方の順になる
select set_config('t.ids', pg_temp.admin(format('select array_agg(id order by sort_order)::text from public.routines where family_id = %L and freq = %L', current_setting('t.f3'), 'weekly')), true);
select ok(pg_temp.race(format('select public.reorder_routines(%L::uuid, %L, %L::uuid[])::text', current_setting('t.f3'), 'weekly', (select array_agg(x order by o desc) from unnest(current_setting('t.ids')::uuid[]) with ordinality u(x, o))),
  format('select public.reorder_routines(%L::uuid, %L, %L::uuid[])::text', current_setting('t.f3'), 'weekly', (select array_agg(x order by (o + 1) % 3, o) from unnest(current_setting('t.ids')::uuid[]) with ordinality u(x, o))), current_setting('t.f3')) like 'waiting=true %', 'AC14 order: two reorders at once both finish');
select is(pg_temp.admin(format('select count(distinct sort_order)::text || ''/'' || count(*)::text from public.routines where family_id = %L and freq = %L and archived_at is null', current_setting('t.f3'), 'weekly')), '3/3', 'AC14 order: positions do not overlap');

-- 同時の作成どうしの並び（同じ区分）
select is(pg_temp.race(pg_temp.create_one(current_setting('t.f3'), gen_random_uuid(), '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'a'),
  pg_temp.create_one(current_setting('t.f3'), gen_random_uuid(), '{"freq":"daily","interval":1,"start_date":"2026-12-01"}', 'b'), current_setting('t.f3')), 'waiting=true created,created', 'AC14 order: two creates at once both finish');
select is(pg_temp.admin(format('select string_agg(sort_order::text, %L order by sort_order) from public.routines where family_id = %L and freq = %L', ',', current_setting('t.f3'), 'daily')), '1,2', 'AC14 order: two creates get positions 1 and 2');

-- 片づけ
select dblink_exec('qa_admin', format('delete from public.routine_assignees where family_id in (%L, %L, %L)', current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3')));
select dblink_exec('qa_admin', format('delete from public.families where id in (%L, %L, %L)', current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3')));
select dblink_exec('qa_admin', (select format('delete from auth.users where id in (%s)', string_agg(quote_literal(current_setting('t.u' || i)), ',')) from generate_series(1, 6) i));
select is(pg_temp.admin(format('select count(*)::text from public.%I where family_id in (%L, %L, %L)', t, current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3'))), '0', 'cleanup: no rows left in ' || t) from unnest(array['members', 'routines', 'family_state']) t;
select is(pg_temp.admin((select format('select count(*)::text from auth.users where id in (%s)', string_agg(quote_literal(current_setting('t.u' || i)), ',')) from generate_series(1, 6) i)), '0', 'cleanup: no test users left');
select dblink_disconnect(n) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) n;
select * from finish();
rollback;
