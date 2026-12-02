-- E-002-be: stamp の同時実行（受入条件 12・13・14 と同じ client_id の同時再送。D-200 / D-201）
-- D-201 (3) の例外: dblink の別接続が自動コミットで行を作り、ファイルの最後で消す。本体は rollback
-- 本体のトランザクションは作った家族の行を書かない・ロックしない（A・B が待つと検出されないデッドロックになる）
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(20);

-- 接続 -----------------------------------------------------------------------
-- 127.0.0.1 は trust で dblink が拒否するので、コンテナの IP に scram でつなぐ
select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);

select dblink_connect(n, current_setting('t.conn')) from unnest(array['admin', 'a', 'b']) as n;

-- 準備（admin は自動コミット） -----------------------------------------------
select
  set_config('t.family', gen_random_uuid()::text, true),
  set_config('t.u1', gen_random_uuid()::text, true),
  set_config('t.u2', gen_random_uuid()::text, true),
  set_config('t.m1', gen_random_uuid()::text, true),
  set_config('t.m2', gen_random_uuid()::text, true),
  set_config('t.r1', gen_random_uuid()::text, true),
  set_config('t.r2', gen_random_uuid()::text, true),
  set_config('t.r3', gen_random_uuid()::text, true),
  set_config('t.r4', gen_random_uuid()::text, true),
  set_config('t.r5', gen_random_uuid()::text, true),
  set_config('t.client', gen_random_uuid()::text, true);

-- 1 回の dblink_exec の複数文は 1 トランザクション
-- day_start_hour は今の時刻 +12 時間にして、実行中に日付が切り替わらないようにする
select dblink_exec('admin', format($sql$
  insert into auth.users (id, email) values
    (%2$L, 'e002-concurrency-%2$s@example.test'),
    (%3$L, 'e002-concurrency-%3$s@example.test');
  insert into public.families (id, name, timezone, day_start_hour) values
    (%1$L, 'E-002 concurrency %1$s', 'Asia/Tokyo',
     (extract(hour from now() at time zone 'Asia/Tokyo')::int + 12) %% 24);
  insert into public.members (id, family_id, user_id, display_name, icon, role) values
    (%4$L, %1$L, %2$L, 'adult 1', 'preset1', 'adult'),
    (%5$L, %1$L, %3$L, 'adult 2', 'preset2', 'adult');
  insert into public.routines (id, family_id, title, icon, sort_order) values
    (%6$L, %1$L, 'routine 1', 'drop', 1),
    (%7$L, %1$L, 'routine 2', 'book', 2),
    (%8$L, %1$L, 'routine 3', 'drop', 3),
    (%9$L, %1$L, 'routine 4', 'book', 4),
    -- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやることを足す（大人 1・大人 2 の両方が担当）
    (%10$L, %1$L, 'routine 5 unstamped', 'drop', 5);
  insert into public.routine_assignees (family_id, routine_id, member_id) values
    (%1$L, %6$L, %4$L),
    (%1$L, %7$L, %5$L),
    (%1$L, %8$L, %4$L),
    (%1$L, %9$L, %5$L),
    (%1$L, %10$L, %4$L),
    (%1$L, %10$L, %5$L);
$sql$,
  current_setting('t.family'), current_setting('t.u1'), current_setting('t.u2'),
  current_setting('t.m1'), current_setting('t.m2'),
  current_setting('t.r1'), current_setting('t.r2'), current_setting('t.r3'), current_setting('t.r4'),
  current_setting('t.r5')));

select set_config('t.today', d::text, true)
from dblink('admin', format('select private.family_date(%L, now())', current_setting('t.family'))) as t(d date);

-- A = 大人 1、B = 大人 2。待ちが解けない場合は timeout で失敗させる
select
  dblink_exec(c.conn, 'set lock_timeout = ''10s'''),
  dblink_exec(c.conn, 'set statement_timeout = ''15s'''),
  dblink_exec(c.conn, 'set role authenticated')
from (values ('a'), ('b')) as c(conn);

select t.claims
from (values ('a', current_setting('t.u1')), ('b', current_setting('t.u2'))) as c(conn, user_id),
  lateral dblink(c.conn, format('select set_config(''request.jwt.claims'', %L, false)',
    json_build_object('sub', c.user_id, 'role', 'authenticated')::text)) as t(claims text);

select set_config('t.pid_a', pid::text, true) from dblink('a', 'select pg_backend_pid()') as t(pid int);
select set_config('t.pid_b', pid::text, true) from dblink('b', 'select pg_backend_pid()') as t(pid int);

-- 補助 -----------------------------------------------------------------------
-- A・B の両方がロック待ちになるまで最大 5 秒待つ（pg_blocking_pids は現在の状態を返す）
create function pg_temp.both_blocked() returns boolean language plpgsql as $$
begin
  for i in 1..100 loop
    if cardinality(pg_blocking_pids(current_setting('t.pid_a')::int)) > 0
      and cardinality(pg_blocking_pids(current_setting('t.pid_b')::int)) > 0 then
      return true;
    end if;
    perform pg_sleep(0.05);
  end loop;
  return false;
end;
$$;

-- admin が family_state をロックしている間に A・B へ stamp を送り、両方が待ちに入ったかを返す
-- その後 admin を commit して 2 つを同時に進める
create function pg_temp.race(p_sql_a text, p_sql_b text) returns boolean language plpgsql as $$
declare
  v_blocked boolean;
begin
  perform dblink_exec('admin', 'begin');
  perform * from dblink('admin', format(
    'select energy_balance from public.family_state where family_id = %L for update',
    current_setting('t.family'))) as t(balance int);
  perform dblink_send_query('a', p_sql_a);
  perform dblink_send_query('b', p_sql_b);
  v_blocked := pg_temp.both_blocked();
  perform dblink_exec('admin', 'commit');
  return v_blocked;
end;
$$;

-- 非同期の結果を受ける。失敗は {"error": …} にして後続のテストと後片付けを止めない
-- 同じ接続で次を送れるように、空になるまで読む
create function pg_temp.receive(p_conn text) returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  select r into v_result from dblink_get_result(p_conn, false) as t(r jsonb);
  if v_result is null then
    v_result := jsonb_build_object('error', dblink_error_message(p_conn));
  end if;
  perform * from dblink_get_result(p_conn, false) as t(r jsonb);
  return v_result;
end;
$$;

-- p_client を省くと呼ぶたびに別の client_id になる
create function pg_temp.stamp_sql(p_routine text, p_member text, p_client uuid default gen_random_uuid())
returns text language sql as $$
  select format('select public.stamp(%L, %L, %L, %L)',
    p_routine, p_member, current_setting('t.today'), p_client);
$$;

-- AC12: 別ルーティンへの同時押印 ----------------------------------------------
select ok(
  pg_temp.race(
    pg_temp.stamp_sql(current_setting('t.r1'), current_setting('t.m1')),
    pg_temp.stamp_sql(current_setting('t.r2'), current_setting('t.m2'))
  ),
  'AC12 (F-0008): both calls were in flight at the same time (both waited on a lock)'
);
select set_config('t.a', pg_temp.receive('a')::text, true);
select set_config('t.b', pg_temp.receive('b')::text, true);

select results_eq(
  $$ select r ->> 'outcome', r ->> 'error'
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r $$,
  $$ values ('created'::text, null::text), ('created'::text, null::text) $$,
  'AC12 (F-0008): both calls return created'
);
select results_eq(
  $$ select (r ->> 'energy_balance')::int
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r
     order by 1 $$,
  $$ values (1), (2) $$,
  'AC12 (F-0008): returned balances are 1 and 2 (the second call saw the first)'
);
select results_eq(
  $$ select routine_id, member_id, created_by from public.stamps
     where family_id = current_setting('t.family')::uuid
     order by member_id = current_setting('t.m2')::uuid $$,
  $$ values
    (current_setting('t.r1')::uuid, current_setting('t.m1')::uuid, current_setting('t.m1')::uuid),
    (current_setting('t.r2')::uuid, current_setting('t.m2')::uuid, current_setting('t.m2')::uuid) $$,
  'AC12 (F-0008): two stamp rows, one by each adult'
);
select is(
  (select energy_balance from public.family_state where family_id = current_setting('t.family')::uuid),
  2, 'AC12 (F-0008): energy_balance is 2'
);
select results_eq(
  $$ select l.amount, s.routine_id from public.energy_ledger l
     left join public.stamps s on s.id = l.ref_id
     where l.family_id = current_setting('t.family')::uuid
     order by s.member_id = current_setting('t.m2')::uuid $$,
  $$ values (1, current_setting('t.r1')::uuid), (1, current_setting('t.r2')::uuid) $$,
  'AC12 (F-0008): two ledger rows of +1, one for each stamp'
);

-- AC13: 同じ（routine, member, date）への同時押印 ------------------------------
select ok(
  pg_temp.race(
    pg_temp.stamp_sql(current_setting('t.r3'), current_setting('t.m1')),
    pg_temp.stamp_sql(current_setting('t.r3'), current_setting('t.m1'))
  ),
  'AC13 (F-0205): both calls were in flight at the same time (both waited on a lock)'
);
select set_config('t.a', pg_temp.receive('a')::text, true);
select set_config('t.b', pg_temp.receive('b')::text, true);

select results_eq(
  $$ select r ->> 'outcome', (r ->> 'energy_added')::int, r ->> 'error'
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r
     order by 1 $$,
  $$ values ('created'::text, 1, null::text), ('duplicate'::text, 0, null::text) $$,
  'AC13 (F-0205): both calls succeed, one created and one duplicate'
);
select results_eq(
  $$ select (r #>> '{stamp,id}')::uuid
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r $$,
  $$ select s.id from public.stamps s, generate_series(1, 2)
     where s.routine_id = current_setting('t.r3')::uuid $$,
  'AC13 (F-0205): both calls return the same stored stamp'
);
select is(
  (select count(*)::int from public.stamps
   where routine_id = current_setting('t.r3')::uuid
     and member_id = current_setting('t.m1')::uuid
     and date = current_setting('t.today')::date),
  1, 'AC13 (F-0205): one stamp row for the pair'
);
select is(
  (select energy_balance from public.family_state where family_id = current_setting('t.family')::uuid),
  3, 'AC13 (F-0205): energy_balance increases by 1 only'
);
select is(
  (select count(*)::int from public.energy_ledger where family_id = current_setting('t.family')::uuid),
  3, 'AC13 (F-0205): one ledger row is added'
);

-- idempotency-1.2: 同じ client_id・同じ引数の同時再送 -------------------------
select ok(
  pg_temp.race(
    pg_temp.stamp_sql(current_setting('t.r4'), current_setting('t.m2'), current_setting('t.client')::uuid),
    pg_temp.stamp_sql(current_setting('t.r4'), current_setting('t.m2'), current_setting('t.client')::uuid)
  ),
  'idempotency-1.2: both calls were in flight at the same time (both waited on a lock)'
);
select set_config('t.a', pg_temp.receive('a')::text, true);
select set_config('t.b', pg_temp.receive('b')::text, true);

select results_eq(
  $$ select r ->> 'outcome', (r ->> 'energy_added')::int, r ->> 'error'
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r
     order by 1 $$,
  $$ values ('created'::text, 1, null::text), ('replayed'::text, 0, null::text) $$,
  'idempotency-1.2: same client_id, one call is created and the other replayed'
);
select results_eq(
  $$ select (r #>> '{stamp,id}')::uuid
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r $$,
  $$ select s.id from public.stamps s, generate_series(1, 2)
     where s.client_id = current_setting('t.client')::uuid $$,
  'idempotency-1.2: both calls return the same stored stamp'
);
select is(
  (select count(*)::int from public.stamps
   where routine_id = current_setting('t.r4')::uuid
     and member_id = current_setting('t.m2')::uuid
     and date = current_setting('t.today')::date),
  1, 'idempotency-1.2: one stamp row for the pair'
);
select is(
  (select energy_balance from public.family_state where family_id = current_setting('t.family')::uuid),
  4, 'idempotency-1.2: energy_balance increases by 1 only'
);
select is(
  (select count(*)::int from public.energy_ledger where family_id = current_setting('t.family')::uuid),
  4, 'idempotency-1.2: one ledger row is added'
);

-- AC14: 台帳と残高（削除の前に確かめる） ------------------------------------
select is(
  (select sum(amount)::int from public.energy_ledger where family_id = current_setting('t.family')::uuid),
  (select energy_balance from public.family_state where family_id = current_setting('t.family')::uuid),
  'AC14 (F-0208): sum of ledger equals energy_balance after concurrent calls'
);

-- 後片付け -------------------------------------------------------------------
select dblink_exec('admin', format('delete from public.families where id = %L', current_setting('t.family')));
select dblink_exec('admin', format('delete from auth.users where id in (%L, %L)',
  current_setting('t.u1'), current_setting('t.u2')));

select is(
  (select count(*) from public.families where id = current_setting('t.family')::uuid)
  + (select count(*) from auth.users
     where id in (current_setting('t.u1')::uuid, current_setting('t.u2')::uuid)),
  0::bigint, 'cleanup: the family and the two auth users are deleted'
);

select dblink_disconnect(n) from unnest(array['admin', 'a', 'b']) as n;

select * from finish();
rollback;
