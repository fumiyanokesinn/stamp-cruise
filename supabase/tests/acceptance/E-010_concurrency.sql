-- E-010-be 受入（QA）条件 6: 人数が上限の 1 つ手前の家族への 2 接続からの同時の子どもの追加（F-0624）
-- D-406 (qa PM) と同じく D-023 (backend PM) の rollback 規則の例外（D-408 (qa PM)）:
-- dblink の別接続が自動コミットで家族・ユーザー・メンバーを作り、実行ごとに一意の id と名前 `QA E-010 concurrency <uuid>` の家族を使い、
-- seed の家族に触れず、ファイルの最後で dblink から消して残りが 0 であることを assert する。本体のトランザクションは rollback で閉じる。
-- 重なりは「門」で強制する: 第 3 接続が family_state の行を FOR UPDATE で持ったまま A・B を非同期に送り、
-- 両方がロック待ちになったことを確かめてから門を開ける。門なしの競争も 1 回流す
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(18);

select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);
select dblink_connect(n, current_setting('t.conn')) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) as n;

select
  set_config('t.f1', gen_random_uuid()::text, true),
  set_config('t.f2', gen_random_uuid()::text, true),
  set_config('t.f3', gen_random_uuid()::text, true),
  set_config('t.u1', gen_random_uuid()::text, true),
  set_config('t.u2', gen_random_uuid()::text, true),
  set_config('t.u3', gen_random_uuid()::text, true),
  set_config('t.u4', gen_random_uuid()::text, true),
  set_config('t.u5', gen_random_uuid()::text, true),
  set_config('t.u6', gen_random_uuid()::text, true);

-- 準備（qa_admin は自動コミット）。f1・f2 は 7 人（大人 2 + 子ども 5）、f3 は 6 人（大人 2 + 子ども 4） ----------
select dblink_exec('qa_admin', format($sql$
  insert into auth.users (id, email) values
    (%4$L, 'qa-e010-concurrency-%4$s@example.test'), (%5$L, 'qa-e010-concurrency-%5$s@example.test'),
    (%6$L, 'qa-e010-concurrency-%6$s@example.test'), (%7$L, 'qa-e010-concurrency-%7$s@example.test'),
    (%8$L, 'qa-e010-concurrency-%8$s@example.test'), (%9$L, 'qa-e010-concurrency-%9$s@example.test');
  insert into public.families (id, name) values
    (%1$L, 'QA E-010 concurrency %1$s'), (%2$L, 'QA E-010 concurrency %2$s'), (%3$L, 'QA E-010 concurrency %3$s');
  insert into public.members (family_id, user_id, display_name, icon, role) values
    (%1$L, %4$L, 'adult 1', 'preset1', 'adult'), (%1$L, %5$L, 'adult 2', 'preset2', 'adult'),
    (%2$L, %6$L, 'adult 1', 'preset1', 'adult'), (%2$L, %7$L, 'adult 2', 'preset2', 'adult'),
    (%3$L, %8$L, 'adult 1', 'preset1', 'adult'), (%3$L, %9$L, 'adult 2', 'preset2', 'adult');
  insert into public.members (family_id, display_name, icon, role)
  select f, 'kid ' || i, 'preset3', 'child' from unnest(array[%1$L, %2$L]::uuid[]) f, generate_series(1, 5) i;
  insert into public.members (family_id, display_name, icon, role)
  select %3$L, 'kid ' || i, 'preset3', 'child' from generate_series(1, 4) i;
$sql$,
  current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3'),
  current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'),
  current_setting('t.u4'), current_setting('t.u5'), current_setting('t.u6')));

select dblink_exec(c, 'set lock_timeout = ''15s'''), dblink_exec(c, 'set statement_timeout = ''20s'''),
       dblink_exec(c, 'set role authenticated')
from unnest(array['qa_a', 'qa_b']) as c;
select dblink_exec('qa_gate', 'set lock_timeout = ''15s''');
select set_config('t.pid_a', p::text, true) from dblink('qa_a', 'select pg_backend_pid()') as t(p int);
select set_config('t.pid_b', p::text, true) from dblink('qa_b', 'select pg_backend_pid()') as t(p int);

-- 補助 ----------------------------------------------------------------------
create function pg_temp.login(p_conn text, p_uid text) returns text language sql as $$
  select v from dblink(p_conn, format('select set_config(''request.jwt.claims'', %L, false)',
    json_build_object('sub', p_uid, 'role', 'authenticated')::text)) as t(v text);
$$;

create function pg_temp.send(p_conn text, p_family text, p_name text, p_client uuid) returns int language sql as $$
  select dblink_send_query(p_conn, format('select public.add_child(%L, %L, %L, %L)::text', p_family, p_name, 'preset4', p_client));
$$;

-- 結果を取り出す。エラーなら {"outcome": "ERROR", "error": <メッセージ>}（本体を abort させない）
create function pg_temp.take(p_conn text) returns jsonb language plpgsql as $$
declare v text; e text;
begin
  select r into v from dblink_get_result(p_conn, false) as t(r text);
  e := dblink_error_message(p_conn);
  perform 1 from dblink_get_result(p_conn, false) as t(r text);
  return coalesce(v::jsonb, jsonb_build_object('outcome', 'ERROR', 'error', e));
end;
$$;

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

create function pg_temp.gate_close(p_family text) returns text language sql as $$
  select dblink_exec('qa_gate', 'begin');
  select r from dblink('qa_gate', format(
    'select family_id::text from public.family_state where family_id = %L for update', p_family)) as t(r text);
$$;

create function pg_temp.committed(p_family text) returns int language sql as $$
  select r from dblink('qa_admin', format('select count(*)::int from public.members where family_id = %L', p_family)) as t(r int);
$$;

create function pg_temp.outcomes(a jsonb, b jsonb) returns text language sql as $$
  select string_agg(o, ',' order by o) from unnest(array[
    case when a ->> 'outcome' = 'ERROR' then case when a ->> 'error' like '%member_limit%' then 'member_limit' else a ->> 'error' end else a ->> 'outcome' end,
    case when b ->> 'outcome' = 'ERROR' then case when b ->> 'error' like '%member_limit%' then 'member_limit' else b ->> 'error' end else b ->> 'outcome' end]) o;
$$;

select is(pg_temp.committed(current_setting('t.f1')), 7, 'setup: family 1 has 7 members (one below the limit)');
select is(pg_temp.committed(current_setting('t.f2')), 7, 'setup: family 2 has 7 members (one below the limit)');

-- 門あり: 家族 1 の大人 2 人が別の名前で同時に追加 ---------------------------------
select pg_temp.login('qa_a', current_setting('t.u1')), pg_temp.login('qa_b', current_setting('t.u2'));
select is(pg_temp.gate_close(current_setting('t.f1')), current_setting('t.f1'), 'AC6 round 1: gate holds family_state');
select pg_temp.send('qa_a', current_setting('t.f1'), 'ゆい', gen_random_uuid());
select pg_temp.send('qa_b', current_setting('t.f1'), 'はると', gen_random_uuid());
select ok(pg_temp.both_waiting(), 'AC6 round 1: both A and B are in flight at the same time (both waiting)');
select dblink_exec('qa_gate', 'commit');
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select is(pg_temp.outcomes(current_setting('t.ra')::jsonb, current_setting('t.rb')::jsonb), 'created,member_limit',
  'AC6 round 1: exactly one created and the other member_limit');
select is(pg_temp.committed(current_setting('t.f1')), 8, 'AC6 round 1: family 1 has 8 members (not 9)');
select is(r, 1, 'AC6 round 1: exactly one child was committed with one of the two names')
from dblink('qa_admin', format('select count(*)::int from public.members where family_id = %L and display_name in (%L, %L)',
  current_setting('t.f1'), 'ゆい', 'はると')) as t(r int);

-- 門なしの競争: 家族 2 ------------------------------------------------------------
select pg_temp.login('qa_a', current_setting('t.u3')), pg_temp.login('qa_b', current_setting('t.u4'));
select pg_temp.send('qa_a', current_setting('t.f2'), 'ゆい', gen_random_uuid());
select pg_temp.send('qa_b', current_setting('t.f2'), 'はると', gen_random_uuid());
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select is(pg_temp.outcomes(current_setting('t.ra')::jsonb, current_setting('t.rb')::jsonb), 'created,member_limit',
  'AC6 round 2: exactly one created and the other member_limit');
select is(pg_temp.committed(current_setting('t.f2')), 8, 'AC6 round 2: family 2 has 8 members (not 9)');

-- 門あり: 家族 3（6 人）に同じ client_id で同時に追加 → 子どもは 1 人だけ（冪等の同時実行） ---------------
select set_config('t.cid', gen_random_uuid()::text, true);
select pg_temp.login('qa_a', current_setting('t.u5')), pg_temp.login('qa_b', current_setting('t.u6'));
select is(pg_temp.gate_close(current_setting('t.f3')), current_setting('t.f3'), 'AC6 round 3: gate holds family_state');
select pg_temp.send('qa_a', current_setting('t.f3'), 'ゆい', current_setting('t.cid')::uuid);
select pg_temp.send('qa_b', current_setting('t.f3'), 'ゆい', current_setting('t.cid')::uuid);
select ok(pg_temp.both_waiting(), 'AC6 round 3: both A and B are in flight at the same time (both waiting)');
select dblink_exec('qa_gate', 'commit');
select set_config('t.ra', pg_temp.take('qa_a')::text, true), set_config('t.rb', pg_temp.take('qa_b')::text, true);
select is(pg_temp.outcomes(current_setting('t.ra')::jsonb, current_setting('t.rb')::jsonb), 'created,replayed',
  'AC6 round 3: same client_id from two connections gives created and replayed');
select is(current_setting('t.ra')::jsonb -> 'member' ->> 'id', current_setting('t.rb')::jsonb -> 'member' ->> 'id',
  'AC6 round 3: both return the same child');
select is(pg_temp.committed(current_setting('t.f3')), 7, 'AC6 round 3: family 3 grew by exactly one (7)');

-- 後片付け（qa_admin、自動コミット） ---------------------------------------------
select dblink_exec('qa_admin', format($sql$
  delete from public.families where id in (%1$L, %2$L, %3$L);
  delete from auth.users where id in (%4$L, %5$L, %6$L, %7$L, %8$L, %9$L);
$sql$,
  current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3'),
  current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'),
  current_setting('t.u4'), current_setting('t.u5'), current_setting('t.u6')));

select is(r, 0, 'cleanup: no committed rows of the test families remain (' || tbl || ')')
from unnest(array['families', 'members', 'family_state']) as tbl,
  lateral dblink('qa_admin', format('select count(*)::int from public.%I where %I in (%L, %L, %L)', tbl,
    case when tbl = 'families' then 'id' else 'family_id' end,
    current_setting('t.f1'), current_setting('t.f2'), current_setting('t.f3'))) as t(r int);
select is(r, 0, 'cleanup: the test auth.users rows are gone')
from dblink('qa_admin', format('select count(*)::int from auth.users where id in (%L, %L, %L, %L, %L, %L)',
  current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'),
  current_setting('t.u4'), current_setting('t.u5'), current_setting('t.u6'))) as t(r int);

select dblink_disconnect(n) from unnest(array['qa_admin', 'qa_gate', 'qa_a', 'qa_b']) as n;

select * from finish();
rollback;
