-- E-012-be-3: 押印・取消の同時実行（受入条件 10）と、「作る → 押す → アーカイブ」の同時実行（受入条件 16）。D-207・D-201
-- D-201 (3) の例外: dblink の別接続が自動コミットで家族・ユーザー・やることを作り、ファイルの最後で消す。
-- 家族名は `E-012 concurrency <uuid>`。本体のトランザクションは作った家族の行を書かない・ロックしない。
-- 家族の day_start_hour は今の時刻 +12 時間にして、実行中に日付が切り替わらない（壁時計に依存しない）。
-- どの組も「a がロックを持ったまま、b が呼んで待つ → a を commit」の順で決める。b が待ちに入ったことも確かめる
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists dblink with schema extensions;
select plan(58);

-- 接続 -----------------------------------------------------------------------
-- 127.0.0.1 は trust で dblink が拒否するので、コンテナの IP に scram でつなぐ
select set_config('t.conn',
  format('host=%s port=5432 dbname=postgres user=postgres password=postgres', host(inet_server_addr())), true);

select dblink_connect(n, current_setting('t.conn')) from unnest(array['admin', 'a', 'b']) as n;

-- ID（実行ごとに一意）。家族 fB = 最後の組の同時押印、fC = 同じ取消の同時送信、fP = 押印と取消、fL = 作る → 押す → アーカイブ
create temp table cc (name text primary key, id uuid not null);
insert into cc select n, gen_random_uuid()
from unnest(array['fB', 'fC', 'fP', 'fL',
  'uB1', 'uB2', 'uC1', 'uC2', 'uP1', 'uP2', 'uL1', 'uL2',
  'mB1', 'mB2', 'mC1', 'mC2', 'mP1', 'mP2', 'mL1', 'mL2',
  'rB1', 'rB2', 'rC', 'rP', 'rQ']) n;
create function pg_temp.cid(p_name text) returns uuid language sql stable as $$
  select c.id from pg_temp.cc c where c.name = p_name;
$$;

-- 準備（admin は自動コミット）-----------------------------------------------------------------
select dblink_exec('admin', (select 'insert into auth.users (id, email) values '
  || string_agg(format('(%L, %L)', c.id, 'e012-concurrency-' || c.id || '@example.test'), ', ')
  from pg_temp.cc c where c.name like 'u%'));
select dblink_exec('admin', (select 'insert into public.families (id, name, timezone, day_start_hour) values '
  || string_agg(format('(%L, %L, %L, (extract(hour from now() at time zone ''Asia/Tokyo'')::int + 12) %% 24)',
       c.id, 'E-012 concurrency ' || c.id, 'Asia/Tokyo'), ', ')
  from pg_temp.cc c where c.name like 'f%'));
select dblink_exec('admin', (select 'insert into public.members (id, family_id, user_id, display_name, icon, role) values '
  || string_agg(format('(%L, %L, %L, %L, %L, ''adult'')',
       pg_temp.cid('m' || substr(u.name, 2)),
       pg_temp.cid('f' || substr(u.name, 2, 1)),
       u.id, 'adult ' || substr(u.name, 2), 'preset1'), ', ')
  from pg_temp.cc u where u.name like 'u%'));
-- 古いやること（3 日前に作った毎日）にして、押印の額（D-506）を +1 に揃える。
-- fB: 2 人がそれぞれ 1 件。fC: 1 件（押すと個人と家族のボーナスが付く）。fP: rP（押して取り消す）と rQ（押さない。ボーナスを付けない）
select dblink_exec('admin', format($sql$
  insert into public.routines (id, family_id, title, icon, sort_order, rule, created_at)
  select v.id, v.family_id, v.title, 'star', v.n,
    private.rule_json('daily', 1, null, null, null, null, null, date '2026-01-01', null, null), now() - interval '3 days'
  from (values
    (%1$L::uuid, %2$L::uuid, 'B1', 1), (%3$L::uuid, %2$L::uuid, 'B2', 2),
    (%4$L::uuid, %5$L::uuid, 'C', 1),
    (%6$L::uuid, %7$L::uuid, 'P', 1), (%8$L::uuid, %7$L::uuid, 'Q', 2)) as v(id, family_id, title, n);
  insert into public.routine_assignees (family_id, routine_id, member_id) values
    (%2$L, %1$L, %9$L), (%2$L, %3$L, %10$L), (%5$L, %4$L, %11$L), (%7$L, %6$L, %12$L), (%7$L, %8$L, %12$L);
$sql$,
  pg_temp.cid('rB1'), pg_temp.cid('fB'), pg_temp.cid('rB2'), pg_temp.cid('rC'), pg_temp.cid('fC'),
  pg_temp.cid('rP'), pg_temp.cid('fP'), pg_temp.cid('rQ'),
  pg_temp.cid('mB1'), pg_temp.cid('mB2'), pg_temp.cid('mC1'), pg_temp.cid('mP1')));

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

-- 自動コミットで 1 回呼ぶ（準備用。a の接続）。失敗は {"error": …}
create function pg_temp.once_a(p_sql text) returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  select r into v_result from dblink('a', p_sql, false) as t(r jsonb);
  if v_result is null then
    v_result := jsonb_build_object('error', dblink_error_message('a'));
  end if;
  return v_result;
end;
$$;

create function pg_temp.today(p_f text) returns date language sql as $$
  select private.family_date(pg_temp.cid(p_f), now());
$$;
create function pg_temp.stamp_sql(p_f text, p_routine uuid, p_member text, p_client uuid default gen_random_uuid())
returns text language sql as $$
  select format('select public.stamp(%L, %L, %L, %L)', p_routine, pg_temp.cid(p_member), pg_temp.today(p_f), p_client);
$$;
create function pg_temp.unstamp_sql(p_stamp uuid) returns text language sql as $$
  select format('select public.unstamp(%L)', p_stamp);
$$;
create function pg_temp.create_sql(p_family text, p_title text, p_assignee text) returns text language sql as $$
  select format('select public.create_routine(%L, %L, %L, %L, %L, %L, null)',
    pg_temp.cid(p_family), gen_random_uuid(), p_title, 'sun',
    '{"freq":"daily","interval":1,"start_date":"2026-01-01"}', array[pg_temp.cid(p_assignee)]);
$$;

create function pg_temp.balance(p_f text) returns integer language sql as $$
  select energy_balance from public.family_state where family_id = pg_temp.cid(p_f);
$$;
-- 押印の分（reason が stamp・unstamp の台帳の合計）
create function pg_temp.ssum(p_f text) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger
  where family_id = pg_temp.cid(p_f) and reason in ('stamp', 'unstamp');
$$;
create function pg_temp.lsum(p_f text, p_reason text) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger
  where family_id = pg_temp.cid(p_f) and reason = p_reason;
$$;
create function pg_temp.lrows(p_f text, p_reason text) returns bigint language sql as $$
  select count(*) from public.energy_ledger where family_id = pg_temp.cid(p_f) and reason = p_reason;
$$;
create function pg_temp.stamps(p_f text) returns bigint language sql as $$
  select count(*) from public.stamps where family_id = pg_temp.cid(p_f);
$$;

-- 1. 2 人がそれぞれ最後の組を同時に押す → 家族のボーナスはちょうど 1 回 ------------------------------------------
select pg_temp.sign_in('a', 'uB1');
select pg_temp.sign_in('b', 'uB2');
select ok(
  pg_temp.race(pg_temp.stamp_sql('fB', pg_temp.cid('rB1'), 'mB1'), pg_temp.stamp_sql('fB', pg_temp.cid('rB2'), 'mB2')),
  'bonus: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'bonus: the call holding the lock first (a) is created');
select is(current_setting('t.a')::jsonb -> 'bonuses',
  jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.cid('mB1'), 'energy_added', 1)),
  'bonus: a gets only its member bonus (the other person is not done yet)');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'created', 'bonus: the waiting call (b) is created');
select is(current_setting('t.b')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.cid('mB2'), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'bonus: b gets its member bonus and the family bonus');
select is(
  (select count(*) from public.daily_bonuses where family_id = pg_temp.cid('fB') and kind = 'family' and canceled_at is null),
  1::bigint, 'bonus: exactly one family bonus row');
select is(pg_temp.lrows('fB', 'bonus_family'), 1::bigint, 'bonus: exactly one family bonus ledger row');
select is(pg_temp.lsum('fB', 'bonus_family'), 2, 'bonus: the family bonus is +2 once');
select is(pg_temp.lsum('fB', 'bonus_member'), 2, 'bonus: each person has +1');
select is(pg_temp.balance('fB'), 6, 'bonus: the balance is 2 stamps + 2 member bonuses + 2');

-- 2. 同じ押印の取消を 2 接続から同時に送る → −1 は 1 回だけ。canceled と replayed ----------------------------------
select pg_temp.sign_in('a', 'uC1');
select pg_temp.sign_in('b', 'uC2');
select set_config('t.sc', pg_temp.once_a(pg_temp.stamp_sql('fC', pg_temp.cid('rC'), 'mC1'))::text, true);
select is(current_setting('t.sc')::jsonb ->> 'outcome', 'created', 'cancel: the stamp to cancel is created (committed)');
select is(pg_temp.balance('fC'), 4, 'cancel: the balance is 4 (stamp 1 + member 1 + family 2)');
select ok(
  pg_temp.race(
    pg_temp.unstamp_sql((current_setting('t.sc')::jsonb -> 'stamp' ->> 'id')::uuid),
    pg_temp.unstamp_sql((current_setting('t.sc')::jsonb -> 'stamp' ->> 'id')::uuid)
  ),
  'cancel: both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'canceled', 'cancel: the call holding the lock first (a) is canceled');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'replayed', 'cancel: the waiting call (b) is replayed');
select is(current_setting('t.a')::jsonb ->> 'energy_removed', '1', 'cancel: a took 1 back');
select is(current_setting('t.b')::jsonb -> 'energy_removed', current_setting('t.a')::jsonb -> 'energy_removed',
  'cancel: b returns the same energy_removed as a');
select is(current_setting('t.b')::jsonb -> 'revoked_bonuses', current_setting('t.a')::jsonb -> 'revoked_bonuses',
  'cancel: b returns the same revoked_bonuses as a');
select is(current_setting('t.a')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.cid('mC1'), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'cancel: the two bonuses were revoked once (-1 and -2)');
select is(pg_temp.lrows('fC', 'unstamp'), 1::bigint, 'cancel: exactly one unstamp ledger row');
select is(pg_temp.lsum('fC', 'unstamp'), -1, 'cancel: the stamp part was taken back once (-1)');
select is(pg_temp.lrows('fC', 'bonus_member_cancel') + pg_temp.lrows('fC', 'bonus_family_cancel'), 2::bigint,
  'cancel: each bonus was revoked once');
select is(pg_temp.balance('fC'), 0, 'cancel: the balance is 0');
select is(pg_temp.stamps('fC'), 0::bigint, 'cancel: the stamp is gone');
select is((select count(*) from private.stamp_cancellations where family_id = pg_temp.cid('fC')), 1::bigint,
  'cancel: one cancellation record');

-- 3. 同じ組への押印と取消が同時 → 台帳の合計と残高が一致する（順序が両方のときに正しい）----------------------------------
select pg_temp.sign_in('a', 'uP1');
select pg_temp.sign_in('b', 'uP2');
select set_config('t.s0', pg_temp.once_a(pg_temp.stamp_sql('fP', pg_temp.cid('rP'), 'mP1'))::text, true);
select is(current_setting('t.s0')::jsonb ->> 'energy_added', '1', 'stamp + cancel: the stamp to cancel is +1 (committed)');

-- 3a. a が取消、b が同じ組を新しい client_id で押す → canceled のあと created
select ok(
  pg_temp.race(
    pg_temp.unstamp_sql((current_setting('t.s0')::jsonb -> 'stamp' ->> 'id')::uuid),
    pg_temp.stamp_sql('fP', pg_temp.cid('rP'), 'mP1')
  ),
  'stamp + cancel (cancel first): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'canceled', 'stamp + cancel (cancel first): the cancel (a) is canceled');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'created', 'stamp + cancel (cancel first): the stamp (b) is created after it');
select is(current_setting('t.b')::jsonb ->> 'energy_added', '1', 'stamp + cancel (cancel first): the new stamp is +1 (the +1 was taken back)');
select is(pg_temp.stamps('fP'), 1::bigint, 'stamp + cancel (cancel first): one stamp is left');
select is(pg_temp.balance('fP'), 1, 'stamp + cancel (cancel first): the balance is 1');
select is(pg_temp.ssum('fP'), 1, 'stamp + cancel (cancel first): the stamp part is +1 in total');

-- 3b. a が同じ組を押す、b がその押印を取消 → duplicate のあと canceled
select set_config('t.s1', (current_setting('t.b')::jsonb -> 'stamp' ->> 'id'), true);
select ok(
  pg_temp.race(
    pg_temp.stamp_sql('fP', pg_temp.cid('rP'), 'mP1'),
    pg_temp.unstamp_sql(current_setting('t.s1')::uuid)
  ),
  'stamp + cancel (stamp first): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'duplicate', 'stamp + cancel (stamp first): the stamp (a) is duplicate');
select is(current_setting('t.b')::jsonb ->> 'outcome', 'canceled', 'stamp + cancel (stamp first): the cancel (b) is canceled after it');
select is(current_setting('t.b')::jsonb ->> 'energy_removed', '1', 'stamp + cancel (stamp first): the cancel took 1 back');
select is(pg_temp.stamps('fP'), 0::bigint, 'stamp + cancel (stamp first): no stamp is left');
select is(pg_temp.balance('fP'), 0, 'stamp + cancel (stamp first): the balance is 0');
select is(pg_temp.ssum('fP'), 0, 'stamp + cancel (stamp first): the stamp part is 0 in total');

-- 4. 2 接続から「作る → 押す → アーカイブ」を同時に送る → 押印の分は合わせて +2 を超えない -------------------------------
select pg_temp.sign_in('a', 'uL1');
select pg_temp.sign_in('b', 'uL2');

-- 1 回目: 作る
select ok(
  pg_temp.race(pg_temp.create_sql('fL', 'A1', 'mL1'), pg_temp.create_sql('fL', 'B1', 'mL2')),
  'loop round 1 (create): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select set_config('t.ra1', current_setting('t.a')::jsonb -> 'routine' ->> 'id', true);
select set_config('t.rb1', current_setting('t.b')::jsonb -> 'routine' ->> 'id', true);
select is(current_setting('t.a')::jsonb ->> 'outcome' || ',' || (current_setting('t.b')::jsonb ->> 'outcome'), 'created,created',
  'loop round 1 (create): both are created');
-- 1 回目: 押す
select ok(
  pg_temp.race(pg_temp.stamp_sql('fL', current_setting('t.ra1')::uuid, 'mL1'), pg_temp.stamp_sql('fL', current_setting('t.rb1')::uuid, 'mL2')),
  'loop round 1 (stamp): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'energy_added' || ',' || (current_setting('t.b')::jsonb ->> 'energy_added'), '1,1',
  'loop round 1 (stamp): both stamps are +1 (two routines made today and both stamped)');
-- 1 回目: アーカイブ
select ok(
  pg_temp.race(format('select public.archive_routine(%L)', current_setting('t.ra1')), format('select public.archive_routine(%L)', current_setting('t.rb1'))),
  'loop round 1 (archive): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome' || ',' || (current_setting('t.b')::jsonb ->> 'outcome'), 'archived,archived',
  'loop round 1 (archive): both are archived');
select is(pg_temp.ssum('fL'), 2, 'loop round 1: the stamp part is +2');

-- 2 回目: 作る → 押す → アーカイブ
select pg_temp.race(pg_temp.create_sql('fL', 'A2', 'mL1'), pg_temp.create_sql('fL', 'B2', 'mL2'));
select set_config('t.b', pg_temp.receive_b()::text, true);
select set_config('t.ra2', current_setting('t.a')::jsonb -> 'routine' ->> 'id', true);
select set_config('t.rb2', current_setting('t.b')::jsonb -> 'routine' ->> 'id', true);
select ok(
  pg_temp.race(pg_temp.stamp_sql('fL', current_setting('t.ra2')::uuid, 'mL1'), pg_temp.stamp_sql('fL', current_setting('t.rb2')::uuid, 'mL2')),
  'loop round 2 (stamp): both calls were in flight at the same time (b waited on the lock)'
);
select set_config('t.b', pg_temp.receive_b()::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome' || ',' || (current_setting('t.b')::jsonb ->> 'outcome'), 'created,created',
  'loop round 2 (stamp): both are created');
select is(current_setting('t.a')::jsonb ->> 'energy_added' || ',' || (current_setting('t.b')::jsonb ->> 'energy_added'), '0,0',
  'loop round 2 (stamp): both stamps are +0');
select pg_temp.race(format('select public.archive_routine(%L)', current_setting('t.ra2')), format('select public.archive_routine(%L)', current_setting('t.rb2')));
select set_config('t.b', pg_temp.receive_b()::text, true);

select cmp_ok(pg_temp.ssum('fL'), '<=', 2, 'loop: the stamp part never goes over +2');
select is(pg_temp.ssum('fL'), 2, 'loop: the stamp part is +2 after two rounds');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.cid('fL') and kind = 'family'), 1::bigint,
  'loop: one family bonus row');
select is(pg_temp.lsum('fL', 'bonus_family'), 2, 'loop: the family bonus is +2 once');
select is(pg_temp.lsum('fL', 'bonus_member'), 2, 'loop: each of the two people has +1 member bonus once');
select is(pg_temp.balance('fL'), 6, 'loop: the balance is 2 + 2 + 2');

-- 台帳と残高（削除の前に確かめる）---------------------------------------------------------------
select is(
  (select count(*)::int from public.family_state s
   where s.family_id in (pg_temp.cid('fB'), pg_temp.cid('fC'), pg_temp.cid('fP'), pg_temp.cid('fL'))
     and coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0) <> s.energy_balance),
  0, 'ledger: sum(energy_ledger.amount) equals energy_balance for all four families'
);

-- 後片付け: 家族を消すと members・routines・stamps・energy_ledger・daily_bonuses・stamp_cancellations・family_state は CASCADE で消える ------
select dblink_exec('admin', (select 'delete from public.families where id in ('
  || string_agg(quote_literal(c.id::text), ', ') || ')' from pg_temp.cc c where c.name like 'f%'));
select dblink_exec('admin', (select 'delete from auth.users where id in ('
  || string_agg(quote_literal(c.id::text), ', ') || ')' from pg_temp.cc c where c.name like 'u%'));

select is(
  (select count(*) from public.families where id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.families where name in (select 'E-012 concurrency ' || c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.members where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.routines where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.routine_assignees where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.stamps where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.energy_ledger where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.daily_bonuses where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from private.stamp_cancellations where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from public.family_state where family_id in (select c.id from pg_temp.cc c where c.name like 'f%'))
  + (select count(*) from auth.users where id in (select c.id from pg_temp.cc c where c.name like 'u%')),
  0::bigint, 'cleanup: the families, their rows and the eight auth users are deleted (0 left)'
);

select dblink_disconnect(n) from unnest(array['admin', 'a', 'b']) as n;

select * from finish();
rollback;
