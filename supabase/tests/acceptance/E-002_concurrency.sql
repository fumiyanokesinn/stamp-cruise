-- E-002-be 受入（QA）条件 12・13・14: 2 接続からの同時押印（F-0008・F-0205・F-0208）
-- D-201 (3) (backend PM) の例外に従う: dblink の別接続が自動コミットで家族・ユーザー・押印を作り、ファイルの最後で消す。
-- 本体のトランザクションは作った家族の行を書かない・ロックしない。実行ごとに一意の id・名前（QA E-002 concurrency <uuid>）。
-- 重なりは「門」で強制する: 第 3 接続が family_state の行を FOR UPDATE で持ったまま A・B を非同期に送り、
-- 両方がロック待ちになったことを確かめてから門を開ける（直列に流れて偶然通る、を防ぐ）。門なしの競争も 1 回ずつ流す。
-- 家族の day_start_hour は今の東京の時刻 +12 時間（実行中に家族の日付が切り替わらない）
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(30);

-- 接続（127.0.0.1 は trust で dblink が拒否するので、コンテナの IP に postgres でつなぐ。D-201 (3)） --
select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);
select dblink_connect(n, current_setting('t.conn')) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) as n;

select
  set_config('t.family', gen_random_uuid()::text, true),
  set_config('t.u1', gen_random_uuid()::text, true),
  set_config('t.u2', gen_random_uuid()::text, true),
  set_config('t.m1', gen_random_uuid()::text, true),
  set_config('t.m2', gen_random_uuid()::text, true),
  set_config('t.mc', gen_random_uuid()::text, true),
  set_config('t.r1', gen_random_uuid()::text, true),
  set_config('t.r2', gen_random_uuid()::text, true),
  set_config('t.r3', gen_random_uuid()::text, true),
  set_config('t.r4', gen_random_uuid()::text, true),
  set_config('t.r5', gen_random_uuid()::text, true);

-- 準備（qa_admin は自動コミット。1 回の dblink_exec は 1 トランザクション） -----------
-- r1: 大人 1 / r2: 大人 2 / r3: 大人 1・大人 2・子ども / r4: 子ども
select dblink_exec('qa_admin', format($sql$
  insert into auth.users (id, email) values
    (%2$L, 'qa-e002-concurrency-%2$s@example.test'),
    (%3$L, 'qa-e002-concurrency-%3$s@example.test');
  insert into public.families (id, name, timezone, day_start_hour) values
    (%1$L, 'QA E-002 concurrency %1$s', 'Asia/Tokyo',
     (extract(hour from now() at time zone 'Asia/Tokyo')::int + 12) %% 24);
  insert into public.members (id, family_id, user_id, display_name, icon, role) values
    (%4$L, %1$L, %2$L, 'adult 1', 'preset1', 'adult'),
    (%5$L, %1$L, %3$L, 'adult 2', 'preset2', 'adult'),
    (%6$L, %1$L, null, 'child', 'preset3', 'child');
  insert into public.routines (id, family_id, title, icon, sort_order) values
    (%7$L, %1$L, 'r1', 'drop', 1), (%8$L, %1$L, 'r2', 'book', 2),
    (%9$L, %1$L, 'r3', 'moon.zzz', 3), (%10$L, %1$L, 'r4', 'drop', 4),
    -- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやること（全員が担当）を足す
    (%11$L, %1$L, 'r5 unstamped', 'drop', 5);
  insert into public.routine_assignees (family_id, routine_id, member_id) values
    (%1$L, %7$L, %4$L), (%1$L, %8$L, %5$L),
    (%1$L, %9$L, %4$L), (%1$L, %9$L, %5$L), (%1$L, %9$L, %6$L),
    (%1$L, %10$L, %6$L),
    (%1$L, %11$L, %4$L), (%1$L, %11$L, %5$L), (%1$L, %11$L, %6$L);
$sql$,
  current_setting('t.family'), current_setting('t.u1'), current_setting('t.u2'),
  current_setting('t.m1'), current_setting('t.m2'), current_setting('t.mc'),
  current_setting('t.r1'), current_setting('t.r2'), current_setting('t.r3'), current_setting('t.r4'), current_setting('t.r5')));

-- A = 大人 1、B = 大人 2 として authenticated で呼ぶ。待ちが解けなければ timeout で失敗させる
select dblink_exec(c, 'set lock_timeout = ''15s'''), dblink_exec(c, 'set statement_timeout = ''20s'''),
       dblink_exec(c, 'set role authenticated')
from unnest(array['qa_a', 'qa_b']) as c;
select t.v
from (values ('qa_a', current_setting('t.u1')), ('qa_b', current_setting('t.u2'))) as c(conn, uid),
  lateral dblink(c.conn, format('select set_config(''request.jwt.claims'', %L, false)',
    json_build_object('sub', c.uid, 'role', 'authenticated')::text)) as t(v text);
select dblink_exec('qa_gate', 'set lock_timeout = ''15s''');

select set_config('t.pid_a', p::text, true) from dblink('qa_a', 'select pg_backend_pid()') as t(p int);
select set_config('t.pid_b', p::text, true) from dblink('qa_b', 'select pg_backend_pid()') as t(p int);

-- 家族の今日は API（family_today）で取る
select set_config('t.today', d::text, true)
from dblink('qa_a', format('select public.family_today(%L, now())', current_setting('t.family'))) as t(d date);

-- 補助（本体のトランザクションと一緒に消える） ------------------------------------
create function pg_temp.send(p_conn text, p_routine text, p_member text, p_client uuid) returns int
language sql as $$
  select dblink_send_query(p_conn, format('select public.stamp(%L, %L, %L, %L)::text',
    p_routine, p_member, current_setting('t.today'), p_client));
$$;

-- 結果を取り出す。エラーなら 'ERROR'（fail_on_error = false で本体を abort させない）。最後の空の結果まで読む
create function pg_temp.take(p_conn text) returns jsonb language plpgsql as $$
declare v text;
begin
  select r into v from dblink_get_result(p_conn, false) as t(r text);
  perform 1 from dblink_get_result(p_conn, false) as t(r text);
  return coalesce(v, '{"outcome":"ERROR"}')::jsonb;
end;
$$;

-- A・B の両方が他のトランザクションを待っているか（最大 10 秒）
create function pg_temp.both_waiting() returns boolean language plpgsql as $$
begin
  for i in 1..200 loop
    if cardinality(pg_blocking_pids(current_setting('t.pid_a')::int)) > 0
      and cardinality(pg_blocking_pids(current_setting('t.pid_b')::int)) > 0 then
      return true;
    end if;
    perform pg_sleep(0.05);
  end loop;
  return false;
end;
$$;

create function pg_temp.gate_close() returns text language sql as $$
  select dblink_exec('qa_gate', 'begin');
  select r from dblink('qa_gate', format(
    'select family_id::text from public.family_state where family_id = %L for update',
    current_setting('t.family'))) as t(r text);
$$;

-- 確定済み（コミット済み）の状態を qa_admin から見る
create function pg_temp.committed() returns text language sql as $$
  select r from dblink('qa_admin', format($q$
    select format('stamps=%%s ledger=%%s sum=%%s balance=%%s',
      (select count(*) from public.stamps where family_id = %1$L),
      (select count(*) from public.energy_ledger where family_id = %1$L),
      (select coalesce(sum(amount), 0) from public.energy_ledger where family_id = %1$L),
      (select energy_balance from public.family_state where family_id = %1$L))$q$,
    current_setting('t.family'))) as t(r text);
$$;

select is(pg_temp.committed(), 'stamps=0 ledger=0 sum=0 balance=0', 'setup: the test family starts empty');

-- 条件 12: 別ルーティンへの同時押印（門あり） -----------------------------------
select is(pg_temp.gate_close(), current_setting('t.family'), 'AC12 round 1: gate holds family_state');
select pg_temp.send('qa_a', current_setting('t.r1'), current_setting('t.m1'), gen_random_uuid());
select pg_temp.send('qa_b', current_setting('t.r2'), current_setting('t.m2'), gen_random_uuid());
select ok(pg_temp.both_waiting(), 'AC12 round 1: both A and B are in flight at the same time (both waiting)');
select dblink_exec('qa_gate', 'commit');
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select is(current_setting('t.ra')::jsonb ->> 'outcome', 'created', 'AC12 round 1: A succeeds (created)');
select is(current_setting('t.rb')::jsonb ->> 'outcome', 'created', 'AC12 round 1: B succeeds (created)');
select is(array[(current_setting('t.ra')::jsonb ->> 'energy_balance')::int, (current_setting('t.rb')::jsonb ->> 'energy_balance')::int]
    <@ array[1, 2] and (current_setting('t.ra')::jsonb ->> 'energy_balance') <> (current_setting('t.rb')::jsonb ->> 'energy_balance'),
  true, 'AC12 round 1: the two returned balances are 1 and 2 (no lost update)');
select is(pg_temp.committed(), 'stamps=2 ledger=2 sum=2 balance=2', 'AC12 round 1: balance equals the number of stamps (2)');

-- 条件 12: 門なしの競争 -----------------------------------------------------
select pg_temp.send('qa_a', current_setting('t.r3'), current_setting('t.m1'), gen_random_uuid());
select pg_temp.send('qa_b', current_setting('t.r4'), current_setting('t.mc'), gen_random_uuid());
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select is(current_setting('t.ra')::jsonb ->> 'outcome', 'created', 'AC12 round 2: A succeeds (created)');
select is(current_setting('t.rb')::jsonb ->> 'outcome', 'created', 'AC12 round 2: B succeeds (created)');
select is(pg_temp.committed(), 'stamps=4 ledger=4 sum=4 balance=4', 'AC12 round 2: balance equals the number of stamps (4)');

-- 条件 13: 同じ組（r3・子ども）に別の client_id で同時押印（門あり） --------------
select set_config('t.ca', gen_random_uuid()::text, true), set_config('t.cb', gen_random_uuid()::text, true);
select is(pg_temp.gate_close(), current_setting('t.family'), 'AC13 round 3: gate holds family_state');
select pg_temp.send('qa_a', current_setting('t.r3'), current_setting('t.mc'), current_setting('t.ca')::uuid);
select pg_temp.send('qa_b', current_setting('t.r3'), current_setting('t.mc'), current_setting('t.cb')::uuid);
select ok(pg_temp.both_waiting(), 'AC13 round 3: both A and B are in flight at the same time (both waiting)');
select dblink_exec('qa_gate', 'commit');
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select set_eq(
  format('values (%L::text), (%L::text)', current_setting('t.ra')::jsonb ->> 'outcome', current_setting('t.rb')::jsonb ->> 'outcome'),
  $$values ('created'::text), ('duplicate'::text)$$,
  'AC13 round 3: both succeed, one created and one duplicate');
select is(current_setting('t.ra')::jsonb -> 'stamp' ->> 'id', current_setting('t.rb')::jsonb -> 'stamp' ->> 'id',
  'AC13 round 3: both return the same stamp');
select is((current_setting('t.ra')::jsonb ->> 'energy_added')::int + (current_setting('t.rb')::jsonb ->> 'energy_added')::int, 1,
  'AC13 round 3: energy_added totals 1');
select is(r, 1, 'AC13 round 3: stamps has exactly 1 row for (r3, child, today)')
from dblink('qa_admin', format('select count(*)::int from public.stamps where routine_id = %L and member_id = %L and date = %L',
  current_setting('t.r3'), current_setting('t.mc'), current_setting('t.today'))) as t(r int);
select is(pg_temp.committed(), 'stamps=5 ledger=5 sum=5 balance=5', 'AC13 round 3: balance is +1 only (5)');

-- 条件 13: 同じ組（r3・大人 2）の門なしの競争 -----------------------------------
select set_config('t.ca', gen_random_uuid()::text, true), set_config('t.cb', gen_random_uuid()::text, true);
select pg_temp.send('qa_a', current_setting('t.r3'), current_setting('t.m2'), current_setting('t.ca')::uuid);
select pg_temp.send('qa_b', current_setting('t.r3'), current_setting('t.m2'), current_setting('t.cb')::uuid);
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select set_eq(
  format('values (%L::text), (%L::text)', current_setting('t.ra')::jsonb ->> 'outcome', current_setting('t.rb')::jsonb ->> 'outcome'),
  $$values ('created'::text), ('duplicate'::text)$$,
  'AC13 round 4: both succeed, one created and one duplicate');
select is(current_setting('t.ra')::jsonb -> 'stamp' ->> 'id', current_setting('t.rb')::jsonb -> 'stamp' ->> 'id',
  'AC13 round 4: both return the same stamp');
select is(pg_temp.committed(), 'stamps=6 ledger=6 sum=6 balance=6', 'AC13 round 4: balance is +1 only (6)');

-- 条件 14: 台帳と残高（コミット済みの状態で） ----------------------------------
select is(r, 0, 'AC14: every stamp of the test family has exactly one +1 ledger row')
from dblink('qa_admin', format($q$
  select count(*)::int from public.stamps s
  where s.family_id = %1$L
    and (select count(*) from public.energy_ledger l where l.ref_id = s.id and l.amount = 1 and l.reason = 'stamp') <> 1$q$,
  current_setting('t.family'))) as t(r int);
select is(r, 0, 'AC14: for every committed family, sum(energy_ledger.amount) = family_state.energy_balance')
from dblink('qa_admin', $q$
  select count(*)::int from public.families f
  left join public.family_state s on s.family_id = f.id
  where coalesce(s.energy_balance, -1) <> (select coalesce(sum(l.amount), 0) from public.energy_ledger l where l.family_id = f.id)$q$)
  as t(r int);

-- 後片付け（qa_admin、自動コミット）。家族の削除で CASCADE、ユーザーも消す -------------
select dblink_exec('qa_admin', format($sql$
  delete from public.families where id = %1$L;
  delete from auth.users where id in (%2$L, %3$L);
$sql$, current_setting('t.family'), current_setting('t.u1'), current_setting('t.u2')));

select is(r, 0, 'cleanup: no committed rows of the test family remain (' || tbl || ')')
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as tbl,
  lateral dblink('qa_admin', format('select count(*)::int from public.%I where %I = %L', tbl,
    case when tbl = 'families' then 'id' else 'family_id' end, current_setting('t.family'))) as t(r int);
select is(r, 0, 'cleanup: the test auth.users rows are gone')
from dblink('qa_admin', format('select count(*)::int from auth.users where id in (%L, %L)',
  current_setting('t.u1'), current_setting('t.u2'))) as t(r int);

select dblink_disconnect(n) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) as n;

select * from finish();
rollback;
