-- E-011-be 受入（QA）条件 1・2: 作成と入力の拒否（F-0801・F-0821）。契約 D-204 (a)(d)・D-125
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

select plan(42);

-- 準備: 家族 A（大人 1・子ども 2）、家族 B（大人 1）
select set_config('t.ua', gen_random_uuid()::text, true), set_config('t.ub', gen_random_uuid()::text, true);
select set_config('t.fa', pg_temp.mk_family(current_setting('t.ua'), 'QA11A', 2)::text, true),
       set_config('t.fb', pg_temp.mk_family(current_setting('t.ub'), 'QA11B')::text, true);
select set_config('t.ma', array_agg(id order by created_at, id)::text, true) from public.members where family_id = current_setting('t.fa')::uuid;
select set_config('t.mb', array_agg(id)::text, true) from public.members where family_id = current_setting('t.fb')::uuid;
create temp table m as select row_number() over (order by role, created_at, id) as n, id from public.members
  where family_id = current_setting('t.fa')::uuid;

-- 条件 1: 作成 ---------------------------------------------------------------
select set_config('t.c1', gen_random_uuid()::text, true);
select set_config('t.r1', pg_temp.run(current_setting('t.ua'), pg_temp.create_sql(current_setting('t.fa')::uuid, current_setting('t.c1')::uuid,
  E' \t　歯みがき \n', 'figure.walk', pg_temp.rule('weekly', '{"weekdays":[5,1,3]}'), (select array_agg(id) from m where n in (1, 3)), '21:30'))::text, true);
select is(current_setting('t.r1')::jsonb ->> 'outcome', 'created', 'AC1: created');
select is(current_setting('t.r1')::jsonb -> 'routine' ->> 'title', '歯みがき', 'AC1: title is trimmed (half/full spaces, tab, newline)');
select is(current_setting('t.r1')::jsonb #> '{routine,rule,weekdays}', '[1,3,5]'::jsonb, 'AC1: weekdays come back ascending');
select is((current_setting('t.r1')::jsonb -> 'routine' ->> 'archived_at'), null, 'AC1: archived_at null');
select is(current_setting('t.r1')::jsonb -> 'routine' ->> 'time_of_day', '21:30', 'AC1: time_of_day as given');
select is((current_setting('t.r1')::jsonb #> '{routine,rule}') ?& array['freq','interval','weekdays','month_day','week_of_month','weekday','month','start_date','until','count'],
  true, 'AC1: rule has all 10 keys');
select is((select count(*)::int from public.routines where family_id = current_setting('t.fa')::uuid), 1, 'AC1: one routine row');
select is((select count(*)::int from public.routine_assignees where family_id = current_setting('t.fa')::uuid), 2, 'AC1: one assignee row per assignee');
select is((select string_agg(member_id::text, ',' order by member_id) from public.routine_assignees where family_id = current_setting('t.fa')::uuid),
  (select string_agg(id::text, ',' order by id) from m where n in (1, 3)), 'AC1: assignees are exactly those given (adult and child)');
select is((select rule #>> '{weekdays}' from public.routines where family_id = current_setting('t.fa')::uuid), '[1, 3, 5]', 'AC1: stored weekdays ascending');

-- 再送: 同じ client_id・同じ引数（担当者の順だけ変える・規則のキーを省くか null にする）
select set_config('t.snap', pg_temp.snap(current_setting('t.fa')::uuid), true);
select is(pg_temp.run(current_setting('t.ua'), pg_temp.create_sql(current_setting('t.fa')::uuid, current_setting('t.c1')::uuid,
  '歯みがき', 'figure.walk', pg_temp.rule('weekly', '{"weekdays":[1,3,5],"month_day":null,"until":null}'),
  (select array_agg(id order by n desc) from m where n in (1, 3)), '21:30')) -> 'routine' ->> 'id',
  current_setting('t.r1')::jsonb -> 'routine' ->> 'id', 'AC1: resend with same client_id returns the first routine (assignee order and null keys do not matter)');
select is(pg_temp.run(current_setting('t.ua'), pg_temp.create_sql(current_setting('t.fa')::uuid, current_setting('t.c1')::uuid,
  '歯みがき', 'figure.walk', pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from m where n in (1, 3)), '21:30')) ->> 'outcome',
  'replayed', 'AC1: outcome is replayed');
select is(pg_temp.snap(current_setting('t.fa')::uuid), current_setting('t.snap'), 'AC1: resend changes no row');

-- 同じ client_id で別の引数（名前・規則・時間帯・担当者・家族）はエラーで何も書かない
create temp table diff(label text, sql text);
insert into diff
select l, pg_temp.create_sql(current_setting('t.fa')::uuid, current_setting('t.c1')::uuid, ti, 'figure.walk', ru, a, tm) from (values
  ('title',   'べつの名前', pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from m where n in (1,3)), '21:30'),
  ('rule',    '歯みがき', pg_temp.rule('weekly', '{"weekdays":[1,3,4]}'), (select array_agg(id) from m where n in (1,3)), '21:30'),
  ('time',    '歯みがき', pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from m where n in (1,3)), '21:31'),
  ('no time', '歯みがき', pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from m where n in (1,3)), null),
  ('people',  '歯みがき', pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from m where n in (1,2)), '21:30')
) v(l, ti, ru, a, tm);
select is(pg_temp.run(current_setting('t.ua'), sql) ->> 'err', 'SC003 client_id_conflict', 'AC1: same client_id with different ' || label) from diff;
select is(pg_temp.snap(current_setting('t.fa')::uuid), current_setting('t.snap'), 'AC1: conflicting resend writes nothing');
-- 別の家族から同じ client_id
select is(pg_temp.run(current_setting('t.ub'), pg_temp.create_sql(current_setting('t.fb')::uuid, current_setting('t.c1')::uuid, '歯みがき', 'figure.walk',
  pg_temp.rule('weekly', '{"weekdays":[1,3,5]}'), (select array_agg(id) from public.members where family_id = current_setting('t.fb')::uuid), '21:30')) ->> 'err',
  'SC003 client_id_conflict', 'AC1: another family with the same client_id is a conflict');
select is((select count(*)::int from public.routines where family_id = current_setting('t.fb')::uuid), 0, 'AC1: the conflict wrote nothing in family B');

-- 並び: 同じ freq の最後に並ぶ。別の freq は独立
select is((pg_temp.run(current_setting('t.ua'), pg_temp.create_sql(current_setting('t.fa')::uuid, gen_random_uuid(), 'a' || f, 'star', pg_temp.rule(f, e), (select array_agg(id) from m where n = 1), null)) #>> '{routine,sort_order}'),
  want, 'AC1: sort_order of a new ' || f || ' (' || k || ')')
from (values (1, 'weekly', '{"weekdays":[2]}'::jsonb, '2'), (2, 'daily', '{}', '1'), (3, 'daily', '{}', '2'), (4, 'weekly', '{"weekdays":[2]}', '3')) v(k, f, e, want);

-- 条件 2: 入力の拒否 ----------------------------------------------------------
create temp table bad(ord int, label text, sql text, want text);
insert into bad
select o, l, pg_temp.create_sql(current_setting('t.fa')::uuid, gen_random_uuid(), ti, ic, pg_temp.rule('daily'), a, null), w from (values
  (1, 'empty title', '', 'star', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|title'),
  (2, 'blank title (full-width space)', '　 ', 'star', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|title'),
  (3, '21-char title', repeat('あ', 21), 'star', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|title'),
  (4, 'icon uppercase', 'x', 'Star', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|icon'),
  (5, 'icon 65 chars', 'x', repeat('a', 65), (select array_agg(id) from m where n=1), 'SC020 invalid_routine|icon'),
  (6, 'icon empty', 'x', '', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|icon'),
  (7, 'icon newline', 'x', E'star\n', (select array_agg(id) from m where n=1), 'SC020 invalid_routine|icon'),
  (8, 'no assignee', 'x', 'star', '{}'::uuid[], 'SC023 invalid_assignees|empty'),
  (9, 'duplicate assignee', 'x', 'star', (select array_agg(id) || array_agg(id) from m where n=1), 'SC023 invalid_assignees|duplicate'),
  (10, 'assignee of family B', 'x', 'star', (select array_agg(id) from public.members where family_id = current_setting('t.fb')::uuid), '42501 not_family_member|assignee_not_in_family'),
  (11, 'assignee that does not exist', 'x', 'star', array[gen_random_uuid()], '42501 not_family_member|assignee_not_in_family'),
  (12, 'null in assignees', 'x', 'star', array[(select id from m where n=1), null]::uuid[], '22023 invalid_argument')
) v(o, l, ti, ic, a, w);
select set_config('t.snap', pg_temp.snap(current_setting('t.fa')::uuid), true);
select is(pg_temp.run(current_setting('t.ua'), sql) ->> 'err', want, 'AC2: ' || label) from bad order by ord;
select is(pg_temp.snap(current_setting('t.fa')::uuid), current_setting('t.snap'), 'AC2: rejected input writes nothing');

-- 20 文字ちょうどは通る（2 バイト文字でも）。64 文字のアイコンも通る
select is(pg_temp.run(current_setting('t.ua'), pg_temp.create_sql(current_setting('t.fa')::uuid, gen_random_uuid(), repeat('あ', 20), repeat('a', 64), pg_temp.rule('daily'), (select array_agg(id) from m where n=1), null)) ->> 'outcome', 'created', 'AC2: 20-char title and 64-char icon are accepted');

-- 50 件の上限: 終わったやること（過去の once）も数える。アーカイブ済みは数えない
insert into public.routines (family_id, title, icon, rule, sort_order)
select current_setting('t.fb')::uuid, 'o' || i, 'star', '{"freq":"once","interval":1,"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2020-01-01","until":null,"count":null}'::jsonb, i from generate_series(1, 49) i;
insert into public.routines (family_id, title, icon, rule, sort_order, archived_at)
select current_setting('t.fb')::uuid, 'z', 'star', pg_temp.rule('daily') || '{"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"until":null,"count":null}'::jsonb, 99, now();
select is(pg_temp.run(current_setting('t.ub'), pg_temp.create_sql(current_setting('t.fb')::uuid, gen_random_uuid(), '50件目', 'star', pg_temp.rule('daily'), (select array_agg(id) from public.members where family_id = current_setting('t.fb')::uuid), null)) ->> 'outcome', 'created', 'AC2: 50th open routine is accepted');
select set_config('t.snap', pg_temp.snap(current_setting('t.fb')::uuid), true);
select is(pg_temp.run(current_setting('t.ub'), pg_temp.create_sql(current_setting('t.fb')::uuid, gen_random_uuid(), '51件目', 'star', pg_temp.rule('daily'), (select array_agg(id) from public.members where family_id = current_setting('t.fb')::uuid), null)) ->> 'err', 'SC024 routine_limit', 'AC2: 51st open routine is rejected (finished once counts, archived does not)');
select is(pg_temp.snap(current_setting('t.fb')::uuid), current_setting('t.snap'), 'AC2: limit rejection writes nothing');

select * from finish();
rollback;
