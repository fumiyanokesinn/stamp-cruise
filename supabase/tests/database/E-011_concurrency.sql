-- E-011-be-2: 編集の RPC の同時実行（受入条件 14。D-204 (a)・D-201）
-- D-201 (3) の例外: dblink の別接続が自動コミットで家族・ユーザー・ルーティンを作り、ファイルの最後で消す。
-- 家族名は `E-011 concurrency <uuid>`。本体のトランザクションは作った家族の行を書かない・ロックしない
-- どの組も「a がロックを持ったまま、b が呼んで待つ → a を commit」の順で決める。b が待ちに入ったことも確かめる
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(38);

-- 接続 -----------------------------------------------------------------------
-- 127.0.0.1 は trust で dblink が拒否するので、コンテナの IP に scram でつなぐ
select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);

select dblink_connect(n, current_setting('t.conn')) from unnest(array['admin', 'a', 'b']) as n;

-- ID（実行ごとに一意）。家族 fL = 上限、fU = 更新・アーカイブ・別家族の client_id、fR = 並び替えと作成
create temp table cc (name text primary key, id uuid not null);
insert into cc select n, gen_random_uuid()
from unnest(array['fL', 'fU', 'fR', 'u1', 'u2', 'u3', 'u4', 'u5', 'u6',
  'mL1', 'mL2', 'cL', 'mU1', 'mU2', 'cU1', 'cU2', 'mR1', 'mR2', 'cR', 'rU', 'rA', 'rR1', 'rR2']) n;
create function pg_temp.cid(p_name text) returns uuid language sql stable as $$
  select c.id from pg_temp.cc c where c.name = p_name;
$$;
create function pg_temp.sorted(p_ids uuid[]) returns uuid[] language sql immutable as $$
  select array_agg(x order by x) from unnest(p_ids) x;
$$;

-- 準備（admin は自動コミット）-----------------------------------------------------------------
select dblink_exec('admin', (select 'insert into auth.users (id, email) values '
  || string_agg(format('(%L, %L)', c.id, 'e011-concurrency-' || c.id || '@example.test'), ', ')
  from pg_temp.cc c where c.name like 'u%'));
select dblink_exec('admin', (select 'insert into public.families (id, name) values '
  || string_agg(format('(%L, %L)', c.id, 'E-011 concurrency ' || c.id), ', ')
  from pg_temp.cc c where c.name like 'f%'));
select dblink_exec('admin', format($sql$
  insert into public.members (id, family_id, user_id, display_name, icon, role) values
    (%1$L, %2$L, %3$L, 'adult L1', 'preset1', 'adult'), (%4$L, %2$L, %5$L, 'adult L2', 'preset2', 'adult'),
    (%6$L, %2$L, null, 'child L', 'preset3', 'child'),
    (%7$L, %8$L, %9$L, 'adult U1', 'preset1', 'adult'), (%10$L, %8$L, %11$L, 'adult U2', 'preset2', 'adult'),
    (%12$L, %8$L, null, 'child U1', 'preset3', 'child'), (%13$L, %8$L, null, 'child U2', 'preset4', 'child'),
    (%14$L, %15$L, %16$L, 'adult R1', 'preset1', 'adult'), (%17$L, %15$L, %18$L, 'adult R2', 'preset2', 'adult'),
    (%19$L, %15$L, null, 'child R', 'preset3', 'child');
$sql$,
  pg_temp.cid('mL1'), pg_temp.cid('fL'), pg_temp.cid('u1'), pg_temp.cid('mL2'), pg_temp.cid('u2'), pg_temp.cid('cL'),
  pg_temp.cid('mU1'), pg_temp.cid('fU'), pg_temp.cid('u3'), pg_temp.cid('mU2'), pg_temp.cid('u4'),
  pg_temp.cid('cU1'), pg_temp.cid('cU2'),
  pg_temp.cid('mR1'), pg_temp.cid('fR'), pg_temp.cid('u5'), pg_temp.cid('mR2'), pg_temp.cid('u6'), pg_temp.cid('cR')));
-- fL: 未アーカイブ 49 件。fU: rU（毎日・担当 mU1）と rA（毎日・担当 mU1）。fR: 週 rR1=1・rR2=2（担当 mR1）
select dblink_exec('admin', format($sql$
  insert into public.routines (family_id, title, icon, sort_order, rule)
    select %1$L, 'filler ' || n, 'star', n,
      private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-02', null, null)
    from generate_series(1, 49) n;
  insert into public.routines (id, family_id, title, icon, sort_order, rule) values
    (%2$L, %3$L, 'orig', 'sun', 1, private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-02', null, null)),
    (%4$L, %3$L, 'to archive', 'sun', 2, private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-02', null, null)),
    (%5$L, %6$L, 'R1', 'sun', 1, private.rule_json('weekly', 1, array[1], null, null, null, null, date '2026-12-02', null, null)),
    (%7$L, %6$L, 'R2', 'sun', 2, private.rule_json('weekly', 1, array[2], null, null, null, null, date '2026-12-02', null, null));
  insert into public.routine_assignees (family_id, routine_id, member_id) values
    (%3$L, %2$L, %8$L), (%3$L, %4$L, %8$L), (%6$L, %5$L, %9$L), (%6$L, %7$L, %9$L);
$sql$,
  pg_temp.cid('fL'), pg_temp.cid('rU'), pg_temp.cid('fU'), pg_temp.cid('rA'), pg_temp.cid('rR1'), pg_temp.cid('fR'),
  pg_temp.cid('rR2'), pg_temp.cid('mU1'), pg_temp.cid('mR1')));

-- a・b は別の大人の JWT。待ちが解けない場合は timeout で失敗させる
select
  dblink_exec(c.conn, 'set lock_timeout = ''10s'''),
  dblink_exec(c.conn, 'set statement_timeout = ''15s'''),
  dblink_exec(c.conn, 'set role authenticated')
from (values ('a'), ('b')) as c(conn);

select set_config('t.pid_b', pid::text, true) from dblink('b', 'select pg_backend_pid()') as t(pid int);

-- 接続の JWT を切り替える（false = セッション単位）
create function pg_temp.sign_in(p_conn text, p_user text) returns void language plpgsql as $$
begin
  perform * from dblink(p_conn, format('select set_config(''request.jwt.claims'', %L, false)',
    json_build_object('sub', pg_temp.cid(p_user), 'role', 'authenticated')::text)) as t(claims text);
end;
$$;

-- 補助 -----------------------------------------------------------------------
-- b がロック待ちになるまで最大 5 秒待つ
create function pg_temp.b_blocked() returns boolean language plpgsql as $$
begin
  for i in 1..100 loop
    if cardinality(pg_blocking_pids(current_setting('t.pid_b')::int)) > 0 then
      return true;
    end if;
    perform pg_sleep(0.05);
  end loop;
  return false;
end;
$$;

-- a がトランザクション内で呼んでロックを持ったまま、b が呼んで待つ → a を commit
-- a の結果を t.a に入れ、b が待ちに入ったかを返す。b の結果は pg_temp.receive_b で取る
create function pg_temp.race(p_sql_a text, p_sql_b text) returns boolean language plpgsql as $$
declare
  v_blocked boolean;
  v_a jsonb;
begin
  perform dblink_exec('a', 'begin');
  select r into v_a from dblink('a', p_sql_a, false) as t(r jsonb);
  if v_a is null then
    v_a := jsonb_build_object('error', dblink_error_message('a'));
  end if;
  perform set_config('t.a', v_a::text, true);
  perform dblink_send_query('b', p_sql_b);
  v_blocked := pg_temp.b_blocked();
  perform dblink_exec('a', 'commit');
  return v_blocked;
end;
$$;

-- 非同期の結果を受ける。失敗は {"error": …} にして後続のテストと後片付けを止めない
create function pg_temp.receive_b() returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  select r into v_result from dblink_get_result('b', false) as t(r jsonb);
  if v_result is null then
    v_result := jsonb_build_object('error', dblink_error_message('b'));
  end if;
  perform * from dblink_get_result('b', false) as t(r jsonb);
  return v_result;
end;
$$;

create function pg_temp.create_sql(p_family text, p_client uuid, p_title text, p_rule jsonb, p_assignees text[])
returns text language sql as $$
  select format('select public.create_routine(%L, %L, %L, %L, %L, %L, %L)',
    pg_temp.cid(p_family), p_client, p_title, 'sun', p_rule, array(select pg_temp.cid(x) from unnest(p_assignees) x), null);
$$;
create function pg_temp.update_sql(p_routine text, p_title text, p_icon text, p_rule jsonb, p_assignees text[], p_time text)
returns text language sql as $$
  select format('select public.update_routine(%L, %L, %L, %L, %L, %L)',
    pg_temp.cid(p_routine), p_title, p_icon, p_rule, array(select pg_temp.cid(x) from unnest(p_assignees) x), p_time);
$$;
create function pg_temp.sort_of(p_id text) returns integer language sql as $$
  select r.sort_order from public.routines r where r.id = pg_temp.cid(p_id);
$$;

-- 1. 未アーカイブ 49 件の家族に 2 接続から同時に作成 → 50 件を超えない ------------------------------------
select set_config('t.k1', gen_random_uuid()::text, true);
select set_config('t.k2', gen_random_uuid()::text, true);
select pg_temp.sign_in('a', 'u1');
select pg_temp.sign_in('b', 'u2');

select ok(
  pg_temp.race(
    pg_temp.create_sql('fL', current_setting('t.k1')::uuid, '同時 A', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mL1']),
    pg_temp.create_sql('fL', current_setting('t.k2')::uuid, '同時 B', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mL1'])
  ),
  'limit: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'limit: the call holding the lock first (a) is created');
select ok(current_setting('t.b')::jsonb ->> 'error' like '%routine_limit%', 'limit: the waiting call (b) fails with routine_limit');
select is(
  (select count(*) from public.routines where family_id = pg_temp.cid('fL') and archived_at is null), 50::bigint,
  'limit: the family has exactly 50 unarchived routines'
);
select is(
  (select count(*) from public.routines where client_id in (current_setting('t.k1')::uuid, current_setting('t.k2')::uuid)), 1::bigint,
  'limit: only one of the two new routines exists'
);

-- 2. 同じルーティンを別の担当者・別の規則で同時に更新 → 後の更新で全部そろう（混ざらない）-------------------------------
select pg_temp.sign_in('a', 'u3');
select pg_temp.sign_in('b', 'u4');
select ok(
  pg_temp.race(
    pg_temp.update_sql('rU', 'A title', 'moon', '{"freq":"weekly","interval":1,"weekdays":[1],"start_date":"2026-12-02"}', array['mU1', 'cU1'], '07:00'),
    pg_temp.update_sql('rU', 'B title', 'star', '{"freq":"monthly","interval":1,"month_day":15,"start_date":"2026-12-02"}', array['mU2', 'cU2'], '08:00')
  ),
  'update: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'updated', 'update: the call holding the lock first (a) is updated');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'updated', 'update: the waiting call (b) is updated');
select results_eq(
  $$ select r.title, r.icon, r.freq, r.time_of_day, r.rule ->> 'month_day',
            (select array_agg(a.member_id order by a.member_id) from public.routine_assignees a where a.routine_id = r.id)
     from public.routines r where r.id = pg_temp.cid('rU') $$,
  format($$ values ('B title'::text, 'star'::text, 'monthly'::text, '08:00'::text, '15'::text, %L::uuid[]) $$,
    pg_temp.sorted(array[pg_temp.cid('mU2'), pg_temp.cid('cU2')])),
  'update: the row and the assignees all come from one call (b), nothing is mixed'
);
select is(
  (select count(*) from public.routine_assignees where routine_id = pg_temp.cid('rU')), 2::bigint,
  'update: exactly the assignees of that call'
);

-- 2b. b が「a が更新する前の値」をそのまま送る。ロックがあれば a の更新を見てから比べ、updated になる ---------------
select ok(
  pg_temp.race(
    pg_temp.update_sql('rU', 'A2 title', 'cloud', '{"freq":"daily","interval":3,"start_date":"2026-12-02"}', array['mU1'], null),
    pg_temp.update_sql('rU', 'B title', 'star', '{"freq":"monthly","interval":1,"month_day":15,"start_date":"2026-12-02"}', array['mU2', 'cU2'], '08:00')
  ),
  'update (stale values): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'updated', 'update (stale values): a is updated');
select is(
  current_setting('t.b')::jsonb ->> 'outcome', 'updated',
  'update (stale values): b sent the values from before a, but compares with a''s result after waiting, so it is updated (not unchanged)'
);
select is(
  (select title from public.routines where id = pg_temp.cid('rU')), 'B title', 'update (stale values): the later call (b) wins'
);

-- 3. 同じルーティンを 2 接続から同時にアーカイブ → archived と unchanged（archived_at は 1 つ）------------------------------
select ok(
  pg_temp.race(
    format('select public.archive_routine(%L)', pg_temp.cid('rA')),
    format('select public.archive_routine(%L)', pg_temp.cid('rA'))
  ),
  'archive: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'archived', 'archive: the call holding the lock first (a) is archived');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'unchanged', 'archive: the waiting call (b) is unchanged');
select is(
  current_setting('t.a')::jsonb #>> '{routine,archived_at}', current_setting('t.b')::jsonb #>> '{routine,archived_at}',
  'archive: both calls return the same archived_at (it is not rewritten)'
);

-- 4. 作成と並び替えが同時 → 区分の中の並びが重ならない --------------------------------------------------------------
-- 4a. a が作成（rR1=1・rR2=2 の後ろに 3）。b は作成前の一覧で並び替え → 待ったあと SC026
select set_config('t.k3', gen_random_uuid()::text, true);
select pg_temp.sign_in('a', 'u5');
select pg_temp.sign_in('b', 'u6');
select ok(
  pg_temp.race(
    pg_temp.create_sql('fR', current_setting('t.k3')::uuid, '新しい週', '{"freq":"weekly","interval":1,"weekdays":[3],"start_date":"2026-12-02"}', array['mR1']),
    format('select public.reorder_routines(%L, %L, %L)', pg_temp.cid('fR'), 'weekly', array[pg_temp.cid('rR2'), pg_temp.cid('rR1')])
  ),
  'create + reorder: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb #>> '{routine,sort_order}', '3', 'create + reorder: the new routine is last (3)');
select ok(current_setting('t.b')::jsonb ->> 'error' like '%stale_order%', 'create + reorder: the reorder with the old list fails with stale_order');
select is(pg_temp.sort_of('rR1') * 10 + pg_temp.sort_of('rR2'), 12, 'create + reorder: the failed reorder wrote nothing (rR1 = 1, rR2 = 2)');

-- 4b. a が並び替え（新しい週・rR2・rR1）。b は同じ区分に作成 → 待ったあと最後（4）に入る
select set_config('t.k4', gen_random_uuid()::text, true);
select ok(
  pg_temp.race(
    format('select public.reorder_routines(%L, %L, %L)', pg_temp.cid('fR'), 'weekly',
      array[(select r.id from public.routines r where r.client_id = current_setting('t.k3')::uuid), pg_temp.cid('rR2'), pg_temp.cid('rR1')]),
    pg_temp.create_sql('fR', current_setting('t.k4')::uuid, 'もう一つ', '{"freq":"weekly","interval":1,"weekdays":[4],"start_date":"2026-12-02"}', array['mR2'])
  ),
  'reorder + create: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'reordered', 'reorder + create: a is reordered');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'created', 'reorder + create: b is created');
select is(current_setting('t.b')::jsonb #>> '{routine,sort_order}', '4', 'reorder + create: the new routine is last (4)');
select is(
  (select string_agg(r.sort_order::text, ',' order by r.sort_order) from public.routines r
   where r.family_id = pg_temp.cid('fR') and r.freq = 'weekly' and r.archived_at is null),
  '1,2,3,4', 'reorder + create: the weekly sort_order values are 1, 2, 3, 4 (no overlap)'
);

-- 5. 同じ client_id・同じ内容の同時の 2 回（同じ家族）→ created と replayed ----------------------------------------------
select set_config('t.k5', gen_random_uuid()::text, true);
select ok(
  pg_temp.race(
    pg_temp.create_sql('fR', current_setting('t.k5')::uuid, '同じ', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mR1']),
    pg_temp.create_sql('fR', current_setting('t.k5')::uuid, '同じ', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mR1'])
  ),
  'replay: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'replay: the call holding the lock first (a) is created');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'replayed', 'replay: the waiting call (b) is replayed');
select is(current_setting('t.a')::jsonb -> 'routine', current_setting('t.b')::jsonb -> 'routine', 'replay: both calls return the same routine');
select is((select count(*) from public.routines where client_id = current_setting('t.k5')::uuid), 1::bigint, 'replay: one routine with the client_id');

-- 6. 別の家族が同じ client_id を同時に使う → 片方だけ作られ、もう片方は SC003（家族ロックでは直列化されない）-------------------
select set_config('t.k6', gen_random_uuid()::text, true);
select pg_temp.sign_in('b', 'u3');
select ok(
  pg_temp.race(
    pg_temp.create_sql('fR', current_setting('t.k6')::uuid, '別の家族', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mR1']),
    pg_temp.create_sql('fU', current_setting('t.k6')::uuid, '別の家族', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}', array['mU1'])
  ),
  'cross-family client_id: both calls were in flight at the same time (b waited on the unique index)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'cross-family client_id: the first call (a) is created');
select ok(current_setting('t.b')::jsonb ->> 'error' like '%client_id_conflict%', 'cross-family client_id: the other family fails with client_id_conflict');
select is((select count(*) from public.routines where client_id = current_setting('t.k6')::uuid), 1::bigint, 'cross-family client_id: one routine with the client_id');

-- 台帳と残高（削除の前に確かめる）---------------------------------------------------------------
select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for all three families'
);

-- 後片付け: 家族を消すと members・routines・routine_assignees・family_state は CASCADE で消える ----------------------------
select dblink_exec('admin', format('delete from public.families where id in (%L, %L, %L)',
  pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')));
select dblink_exec('admin', (select 'delete from auth.users where id in ('
  || string_agg(quote_literal(c.id::text), ', ') || ')' from pg_temp.cc c where c.name like 'u%'));

select is(
  (select count(*) from public.families where id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')))
  + (select count(*) from public.families where name in (select 'E-011 concurrency ' || c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.members where family_id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')))
  + (select count(*) from public.routines where family_id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')))
  + (select count(*) from public.routine_assignees where family_id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')))
  + (select count(*) from public.family_state where family_id in (pg_temp.cid('fL'), pg_temp.cid('fU'), pg_temp.cid('fR')))
  + (select count(*) from auth.users where id in (select c.id from pg_temp.cc c where c.name like 'u%')),
  0::bigint, 'cleanup: the families, their rows and the six auth users are deleted (0 left)'
);

select dblink_disconnect(n) from unnest(array['admin', 'a', 'b']) as n;

select * from finish();
rollback;
