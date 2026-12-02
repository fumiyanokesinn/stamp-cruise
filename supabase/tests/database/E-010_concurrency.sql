-- E-010-be-2: add_child の同時実行（人数上限・同じ client_id の同時再送。D-203 (b-1) / D-201）
-- D-201 (3) の例外: dblink の別接続が自動コミットで行を作り、ファイルの最後で消す。本体は rollback
-- 本体のトランザクションは作った家族の行を書かない・ロックしない
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(23);

-- 接続 -----------------------------------------------------------------------
-- 127.0.0.1 は trust で dblink が拒否するので、コンテナの IP に scram でつなぐ
select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);

select dblink_connect(n, current_setting('t.conn')) from unnest(array['admin', 'a', 'b']) as n;

-- 準備（admin は自動コミット） -----------------------------------------------
-- 家族 1: 大人 2 人（u1・u2）+ 子ども 5 人 = 7 人。家族 2: 大人 2 人（u3・u4）
select
  set_config('t.f1', gen_random_uuid()::text, true),
  set_config('t.f2', gen_random_uuid()::text, true),
  set_config('t.u1', gen_random_uuid()::text, true),
  set_config('t.u2', gen_random_uuid()::text, true),
  set_config('t.u3', gen_random_uuid()::text, true),
  set_config('t.u4', gen_random_uuid()::text, true);

select dblink_exec('admin', format($sql$
  insert into auth.users (id, email) values
    (%3$L, 'e010-concurrency-%3$s@example.test'),
    (%4$L, 'e010-concurrency-%4$s@example.test'),
    (%5$L, 'e010-concurrency-%5$s@example.test'),
    (%6$L, 'e010-concurrency-%6$s@example.test');
  insert into public.families (id, name) values
    (%1$L, 'E-010 concurrency %1$s'),
    (%2$L, 'E-010 concurrency %2$s');
  insert into public.members (family_id, user_id, display_name, icon, role) values
    (%1$L, %3$L, 'adult 1', 'preset1', 'adult'),
    (%1$L, %4$L, 'adult 2', 'preset2', 'adult'),
    (%2$L, %5$L, 'adult 3', 'preset1', 'adult'),
    (%2$L, %6$L, 'adult 4', 'preset2', 'adult');
  insert into public.members (family_id, display_name, icon, role)
    select %1$L, 'kid ' || n, 'preset3', 'child' from generate_series(1, 5) n;
$sql$,
  current_setting('t.f1'), current_setting('t.f2'),
  current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'), current_setting('t.u4')));

-- a・b は別の大人の JWT。待ちが解けない場合は timeout で失敗させる
select
  dblink_exec(c.conn, 'set lock_timeout = ''10s'''),
  dblink_exec(c.conn, 'set statement_timeout = ''15s'''),
  dblink_exec(c.conn, 'set role authenticated')
from (values ('a'), ('b')) as c(conn);

select set_config('t.pid_b', pid::text, true) from dblink('b', 'select pg_backend_pid()') as t(pid int);

-- 接続の JWT を切り替える（false = セッション単位）
create function pg_temp.sign_in(p_conn text, p_user_id text) returns void language plpgsql as $$
begin
  perform * from dblink(p_conn, format('select set_config(''request.jwt.claims'', %L, false)',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text)) as t(claims text);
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

create function pg_temp.add_child_sql(p_family text, p_name text, p_client uuid) returns text language sql as $$
  select format('select public.add_child(%L, %L, %L, %L)', p_family, p_name, 'preset4', p_client);
$$;

-- 7 人の家族に別の client_id・別の名前で同時に追加 ----------------------------
select pg_temp.sign_in('a', current_setting('t.u1'));
select pg_temp.sign_in('b', current_setting('t.u2'));

select ok(
  pg_temp.race(
    pg_temp.add_child_sql(current_setting('t.f1'), 'new A', gen_random_uuid()),
    pg_temp.add_child_sql(current_setting('t.f1'), 'new B', gen_random_uuid())
  ),
  'limit: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);

select results_eq(
  $$ select r ->> 'outcome', r ->> 'error' is not null and r ->> 'error' like '%member_limit%'
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r
     order by 1 nulls last $$,
  $$ values ('created'::text, false), (null::text, true) $$,
  'limit: one call is created, the other fails with member_limit'
);
select is(
  (select count(*)::int from public.members where family_id = current_setting('t.f1')::uuid),
  8, 'limit: the family has 8 members'
);
select is(
  (select count(*)::int from public.members
   where family_id = current_setting('t.f1')::uuid and display_name in ('new A', 'new B')),
  1, 'limit: only one of the two new children exists'
);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'limit: the call holding the lock first (a) is created');
select ok(
  current_setting('t.b')::jsonb ->> 'error' like '%member_limit%', 'limit: the waiting call (b) fails with member_limit'
);

-- 同じ client_id・同じ値の同時の 2 回 -----------------------------------------
select set_config('t.client', gen_random_uuid()::text, true);
select pg_temp.sign_in('a', current_setting('t.u3'));
select pg_temp.sign_in('b', current_setting('t.u4'));

select ok(
  pg_temp.race(
    pg_temp.add_child_sql(current_setting('t.f2'), 'same', current_setting('t.client')::uuid),
    pg_temp.add_child_sql(current_setting('t.f2'), 'same', current_setting('t.client')::uuid)
  ),
  'replay: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);

select results_eq(
  $$ select r ->> 'outcome', r ->> 'error'
     from unnest(array[current_setting('t.a')::jsonb, current_setting('t.b')::jsonb]) as r
     order by 1 $$,
  $$ values ('created'::text, null::text), ('replayed'::text, null::text) $$,
  'replay: one call is created and the other replayed'
);
select is(
  current_setting('t.a')::jsonb -> 'member', current_setting('t.b')::jsonb -> 'member',
  'replay: both calls return the same member'
);
select is(
  (select count(*)::int from public.members where client_id = current_setting('t.client')::uuid),
  1, 'replay: one child with the client_id'
);
select is(
  (select count(*)::int from public.members where family_id = current_setting('t.f2')::uuid),
  3, 'replay: the family has 3 members'
);

-- 台帳と残高（削除の前に確かめる） ------------------------------------------
select is(
  (select count(*)::int from public.families f
   where f.id in (current_setting('t.f1')::uuid, current_setting('t.f2')::uuid)
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = f.id), 0)
         <> (select s.energy_balance from public.family_state s where s.family_id = f.id)),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for both families'
);

-- update_member: 同じ名前への同時変更（a が updated、b はロック待ちのあと SC012） -----
select set_config('t.kid_x', (select id::text from public.members
  where family_id = current_setting('t.f1')::uuid and display_name = 'kid 1'), true);
select set_config('t.kid_y', (select id::text from public.members
  where family_id = current_setting('t.f1')::uuid and display_name = 'kid 2'), true);
select pg_temp.sign_in('a', current_setting('t.u1'));
select pg_temp.sign_in('b', current_setting('t.u2'));

select ok(
  pg_temp.race(
    format('select public.update_member(%L, %L, %L)', current_setting('t.kid_x'), 'N1', 'preset5'),
    format('select public.update_member(%L, %L, %L)', current_setting('t.kid_y'), 'N1', 'preset5')
  ),
  'update_member: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);

select is(current_setting('t.a')::jsonb ->> 'outcome', 'updated', 'update_member: the call holding the lock first (a) is updated');
select ok(
  current_setting('t.b')::jsonb ->> 'error' like '%duplicate_display_name%',
  'update_member: the waiting call (b) fails with duplicate_display_name (not a unique violation)'
);
select is(
  (select count(*)::int from public.members where family_id = current_setting('t.f1')::uuid and display_name = 'N1'),
  1, 'update_member: only one child is named N1'
);

-- setup_fixed_family: 同じ引数の同時の 2 回（service_role の 2 接続） -------------
-- 家族名は 20 文字までなので E-010 conc + uuid の先頭 8 文字（後片付けはこの名前と user で探す）
select
  set_config('t.u5', gen_random_uuid()::text, true),
  set_config('t.u6', gen_random_uuid()::text, true),
  set_config('t.tag', 'E-010 conc ' || left(gen_random_uuid()::text, 8), true);
select dblink_exec('admin', format($sql$
  insert into auth.users (id, email) values
    (%1$L, 'e010-concurrency-%1$s@example.test'),
    (%2$L, 'e010-concurrency-%2$s@example.test');
$sql$, current_setting('t.u5'), current_setting('t.u6')));
select dblink_exec(n, 'set role service_role') from unnest(array['a', 'b']) as n;

select set_config('t.sql_setup', format('select public.setup_fixed_family(%L, %L, %L, %L, %L, %L, %L)',
  current_setting('t.tag'), current_setting('t.u5'), 'adult A', 'preset1', current_setting('t.u6'), 'adult B', 'preset2'), true);

select ok(
  pg_temp.race(current_setting('t.sql_setup'), current_setting('t.sql_setup')),
  'setup: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);

select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'setup: the call holding the lock first (a) is created');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'replayed', 'setup: the waiting call (b) is replayed');
select ok(
  current_setting('t.a')::jsonb ->> 'family_id' is not null
  and current_setting('t.a')::jsonb -> 'family_id' = current_setting('t.b')::jsonb -> 'family_id'
  and current_setting('t.a')::jsonb -> 'member_ids' = current_setting('t.b')::jsonb -> 'member_ids',
  'setup: both calls return the same family_id and member_ids'
);
select is(
  (select count(*)::int from public.families where name = current_setting('t.tag')),
  1, 'setup: one family exists'
);
select is(
  (select count(*)::int from public.members
   where user_id in (current_setting('t.u5')::uuid, current_setting('t.u6')::uuid)),
  2, 'setup: the family has the two members'
);

-- 後片付け -------------------------------------------------------------------
select dblink_exec('admin', format('delete from public.families where id in (%L, %L)',
  current_setting('t.f1'), current_setting('t.f2')));
select dblink_exec('admin', format('delete from public.families where name = %L', current_setting('t.tag')));
select dblink_exec('admin', format('delete from auth.users where id in (%L, %L, %L, %L, %L, %L)',
  current_setting('t.u1'), current_setting('t.u2'), current_setting('t.u3'), current_setting('t.u4'),
  current_setting('t.u5'), current_setting('t.u6')));

select is(
  (select count(*) from public.families where id in (current_setting('t.f1')::uuid, current_setting('t.f2')::uuid))
  + (select count(*) from public.members where family_id in (current_setting('t.f1')::uuid, current_setting('t.f2')::uuid))
  + (select count(*) from public.families where name = current_setting('t.tag'))
  + (select count(*) from public.members
     where user_id in (current_setting('t.u5')::uuid, current_setting('t.u6')::uuid))
  + (select count(*) from auth.users
     where id in (current_setting('t.u1')::uuid, current_setting('t.u2')::uuid,
                  current_setting('t.u3')::uuid, current_setting('t.u4')::uuid,
                  current_setting('t.u5')::uuid, current_setting('t.u6')::uuid)),
  0::bigint, 'cleanup: the families, their members and the six auth users are deleted'
);

select dblink_disconnect(n) from unnest(array['admin', 'a', 'b']) as n;

select * from finish();
rollback;
