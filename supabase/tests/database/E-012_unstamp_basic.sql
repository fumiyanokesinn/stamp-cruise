-- E-012-be-1: unstamp の正常系（押す → 取り消す → 同じ組をもう一度押せる）と再送。D-207 (a)。
-- 細かい条件（受入条件 5〜10・15〜17）は後の別タスクが書く
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0128100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0128200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0128300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e0128400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（Asia/Tokyo。切り替え時刻は引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e0128 family ' || p_f, 'Asia/Tokyo', p_day_start);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer, p_adult boolean) returns void language plpgsql as $$
begin
  if p_adult then
    insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e0128-u' || p_m || '@example.test');
  end if;
  -- created_at を番号順にして、メンバーの固定順（created_at, id）を番号順にする
  insert into public.members (id, family_id, user_id, display_name, icon, role, created_at)
  values (pg_temp.mid(p_m), pg_temp.fid(p_f), case when p_adult then pg_temp.uid(p_m) end, 'm' || p_m, 'preset1',
          case when p_adult then 'adult' else 'child' end, timestamptz '2026-11-01 00:00+09' + p_m * interval '1 minute');
end;
$$;

create function pg_temp.today(p_f integer) returns date language sql as $$
  select private.family_date(pg_temp.fid(p_f), now());
$$;

-- 規則。start は開始日、ほかは既定で使わない
create function pg_temp.rule(p_freq text, p_start date, p_interval integer default 1, p_weekdays integer[] default null,
  p_month_day integer default null, p_month integer default null, p_until date default null, p_count integer default null)
returns jsonb language sql as $$
  select private.rule_json(p_freq, p_interval, p_weekdays, p_month_day, null, null, p_month, p_start, p_until, p_count);
$$;

-- やることを作って担当者（メンバー番号の配列）を付ける。既定は p_days_ago 日前に作った毎日（今日作ったやることの額の決まりを避ける）
create function pg_temp.mk(p_f integer, p_n integer, p_assignees integer[], p_rule jsonb default null,
  p_days_ago integer default 3, p_archived boolean default false) returns void language plpgsql as $$
begin
  insert into public.routines (id, family_id, title, icon, rule, sort_order, created_at, archived_at)
  values (pg_temp.rid(p_n), pg_temp.fid(p_f), 'r' || p_n, 'drop',
          coalesce(p_rule, pg_temp.rule('daily', pg_temp.today(p_f) - 10)), p_n,
          now() - make_interval(days => p_days_ago), case when p_archived then now() end);
  insert into public.routine_assignees (family_id, routine_id, member_id)
  select pg_temp.fid(p_f), pg_temp.rid(p_n), pg_temp.mid(a) from unnest(p_assignees) as a;
end;
$$;

-- ログインして SQL を実行する（authenticated に切り替えて戻す）
create function pg_temp.call(p_user integer, p_sql text) returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(p_user), 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql into v_result;
  reset role;
  return v_result;
end;
$$;

-- 「SQLSTATE message detail」を返す。エラーが無ければ 'no error'
create function pg_temp.err(p_user integer, p_sql text) returns text language plpgsql as $$
declare
  v_state text;
  v_message text;
  v_detail text;
begin
  perform pg_temp.call(p_user, p_sql);
  return 'no error';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_message = message_text, v_detail = pg_exception_detail;
  return concat_ws(' ', v_state, v_message, nullif(v_detail, ''));
end;
$$;

-- stamp / unstamp の SQL。日付は家族 f の今日（p_offset 日ずらせる）
create function pg_temp.stamp_sql(p_f integer, p_routine integer, p_member integer, p_client uuid default gen_random_uuid(),
  p_offset integer default 0) returns text language sql as $$
  select format('select public.stamp(%L, %L, %L, %L)', pg_temp.rid(p_routine), pg_temp.mid(p_member),
    pg_temp.today(p_f) + p_offset, p_client);
$$;
create function pg_temp.st(p_user integer, p_f integer, p_routine integer, p_member integer,
  p_client uuid default gen_random_uuid()) returns jsonb language sql as $$
  select pg_temp.call(p_user, pg_temp.stamp_sql(p_f, p_routine, p_member, p_client));
$$;
create function pg_temp.un(p_user integer, p_stamp uuid) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.unstamp(%L)', p_stamp));
$$;
create function pg_temp.un_err(p_user integer, p_stamp uuid) returns text language sql as $$
  select pg_temp.err(p_user, format('select public.unstamp(%L)', p_stamp));
$$;

-- 家族 f の状態のまとめ
create function pg_temp.snap(p_f integer) returns text language sql as $$
  select format('stamps=%s ledger=%s balance=%s bonuses=%s active=%s cancellations=%s',
    (select count(*) from public.stamps where family_id = pg_temp.fid(p_f)),
    (select count(*) from public.energy_ledger where family_id = pg_temp.fid(p_f)),
    (select energy_balance from public.family_state where family_id = pg_temp.fid(p_f)),
    (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(p_f)),
    (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(p_f) and canceled_at is null),
    (select count(*) from private.stamp_cancellations where family_id = pg_temp.fid(p_f)));
$$;
create function pg_temp.balance(p_f integer) returns integer language sql as $$
  select energy_balance from public.family_state where family_id = pg_temp.fid(p_f);
$$;
-- 台帳の合計と残高が食い違う家族の数（この番号の家族だけ）
create function pg_temp.ledger_mismatch() returns bigint language sql as $$
  select count(*) from public.family_state s
  join public.families f on f.id = s.family_id
  where f.name like 'e012 e0128 family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1: 大人 1・大人 2（ログインする）・こども 3。やることは r1（大人 1 だけ）の 1 つ
-- → 大人 1 が押すと 押印 +1・個人 +1・家族 +2（ほかの 2 人は予定が 0 件）
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, true);
select pg_temp.mkmem(1, 3, false);
select pg_temp.mk(1, 1, array[1]);

select set_config('t.s', pg_temp.st(1, 1, 1, 1)::text, true);
select set_config('t.stamp_id', current_setting('t.s')::jsonb -> 'stamp' ->> 'id', true);
select set_config('t.client', current_setting('t.s')::jsonb -> 'stamp' ->> 'client_id', true);
select is(pg_temp.balance(1), 4, 'setup: stamp +1, member bonus +1, family bonus +2');

-- 押す → 取り消す（別の大人が取り消す）-----------------------------------------
select set_config('t.u', pg_temp.un(2, current_setting('t.stamp_id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'unstamp: another adult cancels the stamp (canceled)');
select is(current_setting('t.u')::jsonb ->> 'energy_removed', '1', 'unstamp: the stamp part is removed (1)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'unstamp: the member bonus and the family bonus are revoked (member, then family)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'unstamp: the returned balance is 0');
select is(current_setting('t.u')::jsonb -> 'stamp' ->> 'id', current_setting('t.stamp_id'), 'unstamp: the returned stamp is the canceled one');
select is((select array_agg(k order by k) from jsonb_object_keys(current_setting('t.u')::jsonb -> 'stamp') k),
  array['client_id', 'created_at', 'created_by', 'date', 'family_id', 'id', 'member_id', 'routine_id'],
  'unstamp: the stamp has the 8 items of D-200');
select is(pg_temp.snap(1), 'stamps=0 ledger=6 balance=0 bonuses=2 active=0 cancellations=1',
  'unstamp: the stamp row is gone, both bonus rows are kept as canceled, one cancellation is recorded');
select results_eq(
  $$ select l.reason, sum(l.amount)::int from public.energy_ledger l
     where l.family_id = 'e0128300-0000-4000-8000-000000000001' group by l.reason order by l.reason $$,
  $$ values ('bonus_family'::text, 2), ('bonus_family_cancel', -2), ('bonus_member', 1), ('bonus_member_cancel', -1),
            ('stamp', 1), ('unstamp', -1) $$,
  'unstamp: the ledger has the stamp, the bonuses and their cancellations'
);

-- 同じ取消の再送 --------------------------------------------------------------
select set_config('t.before', pg_temp.snap(1), true);
select set_config('t.r', pg_temp.un(1, current_setting('t.stamp_id')::uuid)::text, true);
select is(current_setting('t.r')::jsonb ->> 'outcome', 'replayed', 'replay: the same stamp id is replayed');
select is(current_setting('t.r')::jsonb - 'outcome', current_setting('t.u')::jsonb - 'outcome',
  'replay: energy_removed, revoked_bonuses, balance and stamp are the same as the first time');
select is(pg_temp.snap(1), current_setting('t.before'), 'replay: nothing is written');

-- 取り消した押印の client_id の再送は canceled（何も書かない）
select set_config('t.c', pg_temp.st(1, 1, 1, 1, current_setting('t.client')::uuid)::text, true);
select is(current_setting('t.c')::jsonb ->> 'outcome', 'canceled', 'stamp: the client_id of the canceled stamp gives canceled');
select is(current_setting('t.c')::jsonb ->> 'energy_added', '0', 'stamp: canceled adds no energy');
select is(current_setting('t.c')::jsonb -> 'bonuses', '[]'::jsonb, 'stamp: canceled has no bonuses');
select is(current_setting('t.c')::jsonb -> 'stamp' ->> 'id', current_setting('t.stamp_id'), 'stamp: canceled returns the canceled stamp');
select is(pg_temp.snap(1), current_setting('t.before'), 'stamp: canceled writes nothing');

-- 同じ組をもう一度押せる（新しい client_id）。ボーナスは同じ行が付け直される ----------------
select set_config('t.again', pg_temp.st(1, 1, 1, 1)::text, true);
select is(current_setting('t.again')::jsonb ->> 'outcome', 'created', 'restamp: the same pair can be stamped again');
select is(current_setting('t.again')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'restamp: both bonuses are given again');
select is(pg_temp.snap(1), 'stamps=1 ledger=9 balance=4 bonuses=2 active=2 cancellations=1',
  'restamp: the same two daily_bonuses rows are active again (no new rows)');

-- 押し直してボーナスが付き直った後に、古い stamp id の取消をもう一度送る（idempotency-1.2）
select set_config('t.before', pg_temp.snap(1), true);
select set_config('t.r2', pg_temp.un(1, current_setting('t.stamp_id')::uuid)::text, true);
select is(current_setting('t.r2')::jsonb ->> 'outcome', 'replayed', 'late replay: the old stamp id is replayed after the restamp');
select is(current_setting('t.r2')::jsonb - 'outcome' - 'energy_balance', current_setting('t.u')::jsonb - 'outcome' - 'energy_balance',
  'late replay: everything except outcome and energy_balance is the same as the first cancel');
select is((current_setting('t.r2')::jsonb ->> 'energy_balance')::int, 4, 'late replay: energy_balance is the current balance (4)');
select is(pg_temp.snap(1), current_setting('t.before'), 'late replay: nothing is written');
select is((select count(*) from public.stamps where id = (current_setting('t.again')::jsonb -> 'stamp' ->> 'id')::uuid), 1::bigint,
  'late replay: the restamped stamp is still in stamps');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
