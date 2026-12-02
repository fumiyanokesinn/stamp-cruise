-- E-012-be-2: 差し引けない分（受入条件 8・D-045・D-507）。D-207 (d)・(f)
-- 使った状態は D-207 (f) の test_spend で作る（台帳に -額・残高を同じだけ減らす）。自分の家族をファイル内で作る（D-201）
-- 取消で引く順は 押印 → 個人 → 家族。残高 0・1・2・3・足りる（4）のときに引けた額と、押し直しで再加算される額を見る
begin;
create extension if not exists pgtap with schema extensions;
select plan(135);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e012a100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e012a200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e012a300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e012a400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（切り替え時刻・タイムゾーンは引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4, p_tz text default 'Asia/Tokyo') returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e012a family ' || p_f, p_tz, p_day_start);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer, p_adult boolean) returns void language plpgsql as $$
begin
  if p_adult then
    insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e012a-u' || p_m || '@example.test');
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

-- anon（未ログイン）で SQL を実行して「SQLSTATE message」を返す
create function pg_temp.err_anon(p_sql text) returns text language plpgsql as $$
declare
  v_state text;
  v_message text;
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  execute p_sql;
  reset role;
  return 'no error';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
  return concat_ws(' ', v_state, v_message);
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
create function pg_temp.st_err(p_user integer, p_f integer, p_routine integer, p_member integer,
  p_client uuid default gen_random_uuid(), p_offset integer default 0) returns text language sql as $$
  select pg_temp.err(p_user, pg_temp.stamp_sql(p_f, p_routine, p_member, p_client, p_offset));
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
-- 台帳の合計（残高と別に数える）
create function pg_temp.ledger_sum(p_f integer) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger where family_id = pg_temp.fid(p_f);
$$;
-- 付いている（取り消していない）ボーナスの一覧。「kind:メンバー番号」を並べる（家族は kind だけ）
create function pg_temp.active_bonuses(p_f integer) returns text language sql as $$
  select coalesce(string_agg(b.kind || coalesce(':' || right(b.member_id::text, 2)::int, ''), ',' order by b.kind desc, b.member_id), '-')
  from public.daily_bonuses b where b.family_id = pg_temp.fid(p_f) and b.canceled_at is null;
$$;
-- 台帳の合計と残高が食い違う家族の数（このファイルの家族だけ）
create function pg_temp.ledger_mismatch() returns bigint language sql as $$
  select count(*) from public.family_state s
  join public.families f on f.id = s.family_id
  where f.name like 'e012 e012a family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;
-- 「エネルギーを使った状態」を作る（D-207 (f)。台帳に test_spend を足し、残高を同じだけ減らす）
create function pg_temp.spend(p_f integer, p_amount integer) returns void language plpgsql as $$
begin
  insert into public.energy_ledger (family_id, amount, reason, ref_id) values (pg_temp.fid(p_f), -p_amount, 'test_spend', null);
  update public.family_state set energy_balance = energy_balance - p_amount where family_id = pg_temp.fid(p_f);
end;
$$;

-- 家族 f（f = 大人 f = やること f の番号）。大人 1 人・やること 1 つ。押すと 押印 +1・個人 +1・家族 +2（残高 4）
create function pg_temp.setup1(p_f integer, p_days_ago integer default 3) returns void language plpgsql as $$
begin
  perform pg_temp.mkfam(p_f);
  perform pg_temp.mkmem(p_f, p_f, true);
  perform pg_temp.mk(p_f, p_f, array[p_f], null, p_days_ago);
end;
$$;
-- 家族 f の今の押印の id
create function pg_temp.cur(p_f integer) returns uuid language sql as $$
  select id from public.stamps where family_id = pg_temp.fid(p_f) and routine_id = pg_temp.rid(p_f);
$$;
-- 配列の中の kind の項目の key の値（無ければ '-'）
create function pg_temp.pick(p_arr jsonb, p_kind text, p_key text) returns text language sql as $$
  select coalesce((select e ->> p_key from jsonb_array_elements(p_arr) e where e ->> 'kind' = p_kind), '-');
$$;
-- 取消の戻り値のまとめ: 押印の分/個人/家族
create function pg_temp.rm(p_u jsonb) returns text language sql as $$
  select format('%s/%s/%s', p_u ->> 'energy_removed', pg_temp.pick(p_u -> 'revoked_bonuses', 'member', 'energy_removed'),
    pg_temp.pick(p_u -> 'revoked_bonuses', 'family', 'energy_removed'));
$$;
-- 押印の戻り値のまとめ: 押印の分/個人/家族
create function pg_temp.add(p_s jsonb) returns text language sql as $$
  select format('%s/%s/%s', p_s ->> 'energy_added', pg_temp.pick(p_s -> 'bonuses', 'member', 'energy_added'),
    pg_temp.pick(p_s -> 'bonuses', 'family', 'energy_added'));
$$;
-- 台帳の reason ごとの合計（reason:合計 を reason 順に並べる）
create function pg_temp.led(p_f integer) returns text language sql as $$
  select coalesce(string_agg(t.reason || ':' || t.total, ',' order by t.reason), '-')
  from (select l.reason, sum(l.amount) as total from public.energy_ledger l
        where l.family_id = pg_temp.fid(p_f) group by l.reason) t;
$$;
-- 取り消す → 押し直す を 1 回。「結果 取消=… 押し直し=… 残高=…」を返す
create function pg_temp.cyc(p_f integer) returns text language plpgsql as $$
declare
  v_u jsonb;
  v_s jsonb;
begin
  v_u := pg_temp.un(p_f, pg_temp.cur(p_f));
  v_s := pg_temp.st(p_f, p_f, p_f, p_f);
  return format('%s remove=%s add=%s balance=%s', v_s ->> 'outcome', pg_temp.rm(v_u), pg_temp.add(v_s), pg_temp.balance(p_f));
end;
$$;


-- 残高 0（取消の前に 4 使う）。家族 1 ---------------------------------------------------------

select pg_temp.setup1(1);
select pg_temp.st(1, 1, 1, 1);
select is(pg_temp.balance(1), 4, 'setup b=0: stamp 1 + member bonus 1 + family bonus 2');
select pg_temp.spend(1, 4);
select is(pg_temp.balance(1), 0, 'setup b=0: the balance is 0 after spending 4');
select set_config('t.u', pg_temp.un(1, pg_temp.cur(1))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC8 b=0: the cancel succeeds');
select is(pg_temp.rm(current_setting('t.u')::jsonb), '0/0/0', 'AC8 b=0: removed stamp/member/family = 0/0/0 (order: stamp, member, family)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_removed', 0), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 0)), 'AC8 b=0: both bonuses are revoked (even with 0 removed)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'AC8 b=0: the returned balance is 0 (never below 0)');
select is(pg_temp.led(1), 'bonus_family:2,bonus_member:1,stamp:1,test_spend:-4', 'AC8 b=0: the ledger has only what was removed (no row for 0)');
select is(pg_temp.balance(1) || '/' || pg_temp.ledger_sum(1), '0/0', 'AC8 b=0: balance and ledger sum are both 0');
select is((select c.energy_removed || '/' || c.revoked_bonuses::text from private.stamp_cancellations c where c.stamp_id = (current_setting('t.u')::jsonb -> 'stamp' ->> 'id')::uuid), '0/' || (current_setting('t.u')::jsonb -> 'revoked_bonuses')::text, 'AC8 b=0: the cancellation record keeps what was removed');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1) and canceled_at is null), 0::bigint, 'AC8 b=0: both bonus rows are canceled (the star is gone even if energy was not removed)');
select set_config('t.s', pg_temp.st(1, 1, 1, 1)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC8 b=0: the same pair can be stamped again on the same day');
select is(pg_temp.add(current_setting('t.s')::jsonb), '0/0/0', 'AC8 b=0: only what was removed is added again: stamp/member/family = 0/0/0');
select is(current_setting('t.s')::jsonb -> 'bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_added', 0), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 0)), 'AC8 b=0: the bonuses are given again (with the amounts above)');
select is(pg_temp.led(1), 'bonus_family:2,bonus_member:1,stamp:1,test_spend:-4', 'AC8 b=0: the ledger after restamping');
select is(pg_temp.balance(1) || '/' || pg_temp.ledger_sum(1), '0/0', 'AC8 b=0: the balance is back to 0 (no energy was created)');
select is(pg_temp.active_bonuses(1), 'member:1,family', 'AC8 b=0: both bonus rows are active again');

-- 残高 1（取消の前に 3 使う）。家族 2 ---------------------------------------------------------

select pg_temp.setup1(2);
select pg_temp.st(2, 2, 2, 2);
select is(pg_temp.balance(2), 4, 'setup b=1: stamp 1 + member bonus 1 + family bonus 2');
select pg_temp.spend(2, 3);
select is(pg_temp.balance(2), 1, 'setup b=1: the balance is 1 after spending 3');
select set_config('t.u', pg_temp.un(2, pg_temp.cur(2))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC8 b=1: the cancel succeeds');
select is(pg_temp.rm(current_setting('t.u')::jsonb), '1/0/0', 'AC8 b=1: removed stamp/member/family = 1/0/0 (order: stamp, member, family)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(2), 'energy_removed', 0), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 0)), 'AC8 b=1: both bonuses are revoked (even with 0 removed)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'AC8 b=1: the returned balance is 0 (never below 0)');
select is(pg_temp.led(2), 'bonus_family:2,bonus_member:1,stamp:1,test_spend:-3,unstamp:-1', 'AC8 b=1: the ledger has only what was removed (no row for 0)');
select is(pg_temp.balance(2) || '/' || pg_temp.ledger_sum(2), '0/0', 'AC8 b=1: balance and ledger sum are both 0');
select is((select c.energy_removed || '/' || c.revoked_bonuses::text from private.stamp_cancellations c where c.stamp_id = (current_setting('t.u')::jsonb -> 'stamp' ->> 'id')::uuid), '1/' || (current_setting('t.u')::jsonb -> 'revoked_bonuses')::text, 'AC8 b=1: the cancellation record keeps what was removed');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(2) and canceled_at is null), 0::bigint, 'AC8 b=1: both bonus rows are canceled (the star is gone even if energy was not removed)');
select set_config('t.s', pg_temp.st(2, 2, 2, 2)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC8 b=1: the same pair can be stamped again on the same day');
select is(pg_temp.add(current_setting('t.s')::jsonb), '1/0/0', 'AC8 b=1: only what was removed is added again: stamp/member/family = 1/0/0');
select is(current_setting('t.s')::jsonb -> 'bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(2), 'energy_added', 0), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 0)), 'AC8 b=1: the bonuses are given again (with the amounts above)');
select is(pg_temp.led(2), 'bonus_family:2,bonus_member:1,stamp:2,test_spend:-3,unstamp:-1', 'AC8 b=1: the ledger after restamping');
select is(pg_temp.balance(2) || '/' || pg_temp.ledger_sum(2), '1/1', 'AC8 b=1: the balance is back to 1 (no energy was created)');
select is(pg_temp.active_bonuses(2), 'member:2,family', 'AC8 b=1: both bonus rows are active again');

-- 残高 2（取消の前に 2 使う）。家族 3 ---------------------------------------------------------

select pg_temp.setup1(3);
select pg_temp.st(3, 3, 3, 3);
select is(pg_temp.balance(3), 4, 'setup b=2: stamp 1 + member bonus 1 + family bonus 2');
select pg_temp.spend(3, 2);
select is(pg_temp.balance(3), 2, 'setup b=2: the balance is 2 after spending 2');
select set_config('t.u', pg_temp.un(3, pg_temp.cur(3))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC8 b=2: the cancel succeeds');
select is(pg_temp.rm(current_setting('t.u')::jsonb), '1/1/0', 'AC8 b=2: removed stamp/member/family = 1/1/0 (order: stamp, member, family)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(3), 'energy_removed', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 0)), 'AC8 b=2: both bonuses are revoked (even with 0 removed)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'AC8 b=2: the returned balance is 0 (never below 0)');
select is(pg_temp.led(3), 'bonus_family:2,bonus_member:1,bonus_member_cancel:-1,stamp:1,test_spend:-2,unstamp:-1', 'AC8 b=2: the ledger has only what was removed (no row for 0)');
select is(pg_temp.balance(3) || '/' || pg_temp.ledger_sum(3), '0/0', 'AC8 b=2: balance and ledger sum are both 0');
select is((select c.energy_removed || '/' || c.revoked_bonuses::text from private.stamp_cancellations c where c.stamp_id = (current_setting('t.u')::jsonb -> 'stamp' ->> 'id')::uuid), '1/' || (current_setting('t.u')::jsonb -> 'revoked_bonuses')::text, 'AC8 b=2: the cancellation record keeps what was removed');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(3) and canceled_at is null), 0::bigint, 'AC8 b=2: both bonus rows are canceled (the star is gone even if energy was not removed)');
select set_config('t.s', pg_temp.st(3, 3, 3, 3)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC8 b=2: the same pair can be stamped again on the same day');
select is(pg_temp.add(current_setting('t.s')::jsonb), '1/1/0', 'AC8 b=2: only what was removed is added again: stamp/member/family = 1/1/0');
select is(current_setting('t.s')::jsonb -> 'bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(3), 'energy_added', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 0)), 'AC8 b=2: the bonuses are given again (with the amounts above)');
select is(pg_temp.led(3), 'bonus_family:2,bonus_member:2,bonus_member_cancel:-1,stamp:2,test_spend:-2,unstamp:-1', 'AC8 b=2: the ledger after restamping');
select is(pg_temp.balance(3) || '/' || pg_temp.ledger_sum(3), '2/2', 'AC8 b=2: the balance is back to 2 (no energy was created)');
select is(pg_temp.active_bonuses(3), 'member:3,family', 'AC8 b=2: both bonus rows are active again');

-- 残高 3（取消の前に 1 使う）。家族 4 ---------------------------------------------------------

select pg_temp.setup1(4);
select pg_temp.st(4, 4, 4, 4);
select is(pg_temp.balance(4), 4, 'setup b=3: stamp 1 + member bonus 1 + family bonus 2');
select pg_temp.spend(4, 1);
select is(pg_temp.balance(4), 3, 'setup b=3: the balance is 3 after spending 1');
select set_config('t.u', pg_temp.un(4, pg_temp.cur(4))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC8 b=3: the cancel succeeds');
select is(pg_temp.rm(current_setting('t.u')::jsonb), '1/1/1', 'AC8 b=3: removed stamp/member/family = 1/1/1 (order: stamp, member, family)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(4), 'energy_removed', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 1)), 'AC8 b=3: both bonuses are revoked (even with 0 removed)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'AC8 b=3: the returned balance is 0 (never below 0)');
select is(pg_temp.led(4), 'bonus_family:2,bonus_family_cancel:-1,bonus_member:1,bonus_member_cancel:-1,stamp:1,test_spend:-1,unstamp:-1', 'AC8 b=3: the ledger has only what was removed (no row for 0)');
select is(pg_temp.balance(4) || '/' || pg_temp.ledger_sum(4), '0/0', 'AC8 b=3: balance and ledger sum are both 0');
select is((select c.energy_removed || '/' || c.revoked_bonuses::text from private.stamp_cancellations c where c.stamp_id = (current_setting('t.u')::jsonb -> 'stamp' ->> 'id')::uuid), '1/' || (current_setting('t.u')::jsonb -> 'revoked_bonuses')::text, 'AC8 b=3: the cancellation record keeps what was removed');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(4) and canceled_at is null), 0::bigint, 'AC8 b=3: both bonus rows are canceled (the star is gone even if energy was not removed)');
select set_config('t.s', pg_temp.st(4, 4, 4, 4)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC8 b=3: the same pair can be stamped again on the same day');
select is(pg_temp.add(current_setting('t.s')::jsonb), '1/1/1', 'AC8 b=3: only what was removed is added again: stamp/member/family = 1/1/1');
select is(current_setting('t.s')::jsonb -> 'bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(4), 'energy_added', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 1)), 'AC8 b=3: the bonuses are given again (with the amounts above)');
select is(pg_temp.led(4), 'bonus_family:3,bonus_family_cancel:-1,bonus_member:2,bonus_member_cancel:-1,stamp:2,test_spend:-1,unstamp:-1', 'AC8 b=3: the ledger after restamping');
select is(pg_temp.balance(4) || '/' || pg_temp.ledger_sum(4), '3/3', 'AC8 b=3: the balance is back to 3 (no energy was created)');
select is(pg_temp.active_bonuses(4), 'member:4,family', 'AC8 b=3: both bonus rows are active again');

-- 残高 4（取消の前に 0 使う）。家族 5 ---------------------------------------------------------

select pg_temp.setup1(5);
select pg_temp.st(5, 5, 5, 5);
select is(pg_temp.balance(5), 4, 'setup b=4: stamp 1 + member bonus 1 + family bonus 2');
select is(pg_temp.balance(5), 4, 'setup b=4: the balance is 4 after spending 0');
select set_config('t.u', pg_temp.un(5, pg_temp.cur(5))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC8 b=4: the cancel succeeds');
select is(pg_temp.rm(current_setting('t.u')::jsonb), '1/1/2', 'AC8 b=4: removed stamp/member/family = 1/1/2 (order: stamp, member, family)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(5), 'energy_removed', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)), 'AC8 b=4: both bonuses are revoked (even with 0 removed)');
select is((current_setting('t.u')::jsonb ->> 'energy_balance')::int, 0, 'AC8 b=4: the returned balance is 0 (never below 0)');
select is(pg_temp.led(5), 'bonus_family:2,bonus_family_cancel:-2,bonus_member:1,bonus_member_cancel:-1,stamp:1,unstamp:-1', 'AC8 b=4: the ledger has only what was removed (no row for 0)');
select is(pg_temp.balance(5) || '/' || pg_temp.ledger_sum(5), '0/0', 'AC8 b=4: balance and ledger sum are both 0');
select is((select c.energy_removed || '/' || c.revoked_bonuses::text from private.stamp_cancellations c where c.stamp_id = (current_setting('t.u')::jsonb -> 'stamp' ->> 'id')::uuid), '1/' || (current_setting('t.u')::jsonb -> 'revoked_bonuses')::text, 'AC8 b=4: the cancellation record keeps what was removed');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(5) and canceled_at is null), 0::bigint, 'AC8 b=4: both bonus rows are canceled (the star is gone even if energy was not removed)');
select set_config('t.s', pg_temp.st(5, 5, 5, 5)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC8 b=4: the same pair can be stamped again on the same day');
select is(pg_temp.add(current_setting('t.s')::jsonb), '1/1/2', 'AC8 b=4: only what was removed is added again: stamp/member/family = 1/1/2');
select is(current_setting('t.s')::jsonb -> 'bonuses', jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(5), 'energy_added', 1), jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)), 'AC8 b=4: the bonuses are given again (with the amounts above)');
select is(pg_temp.led(5), 'bonus_family:4,bonus_family_cancel:-2,bonus_member:2,bonus_member_cancel:-1,stamp:2,unstamp:-1', 'AC8 b=4: the ledger after restamping');
select is(pg_temp.balance(5) || '/' || pg_temp.ledger_sum(5), '4/4', 'AC8 b=4: the balance is back to 4 (no energy was created)');
select is(pg_temp.active_bonuses(5), 'member:5,family', 'AC8 b=4: both bonus rows are active again');

-- 押す → 取消 → 押し直し を 3 回（older routine, balance 0）。家族 6 ---------------------------------------------

select pg_temp.setup1(6, 3);
select is(pg_temp.st(6, 6, 6, 6) ->> 'energy_added', '1', 'AC8 cycle 6: the first stamp is +1');
select pg_temp.spend(6, 4);
select is(pg_temp.balance(6), 0, 'AC8 cycle 6: the balance is 0 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(6)::text, true);
select set_config('t.c1', pg_temp.cyc(6), true);
select is(pg_temp.ledger_sum(6) - current_setting('t.base')::int, 0, 'AC8 cycle 6: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(6), true);
select is(pg_temp.ledger_sum(6) - current_setting('t.base')::int, 0, 'AC8 cycle 6: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(6), true);
select is(pg_temp.ledger_sum(6) - current_setting('t.base')::int, 0, 'AC8 cycle 6: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=0/0/0 add=0/0/0 balance=0', 'created remove=0/0/0 add=0/0/0 balance=0', 'created remove=0/0/0 add=0/0/0 balance=0'], 'AC8 cycle 6: each round removes and adds the same amounts (created remove=0/0/0 add=0/0/0 balance=0)');
select is(pg_temp.balance(6) || '/' || pg_temp.ledger_sum(6), '0/0', 'AC8 cycle 6: after 3 rounds the balance and the ledger sum are still 0');

-- 押す → 取消 → 押し直し を 3 回（older routine, enough balance）。家族 7 ---------------------------------------------

select pg_temp.setup1(7, 3);
select is(pg_temp.st(7, 7, 7, 7) ->> 'energy_added', '1', 'AC8 cycle 7: the first stamp is +1');
select is(pg_temp.balance(7), 4, 'AC8 cycle 7: the balance is 4 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(7)::text, true);
select set_config('t.c1', pg_temp.cyc(7), true);
select is(pg_temp.ledger_sum(7) - current_setting('t.base')::int, 0, 'AC8 cycle 7: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(7), true);
select is(pg_temp.ledger_sum(7) - current_setting('t.base')::int, 0, 'AC8 cycle 7: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(7), true);
select is(pg_temp.ledger_sum(7) - current_setting('t.base')::int, 0, 'AC8 cycle 7: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=1/1/2 add=1/1/2 balance=4', 'created remove=1/1/2 add=1/1/2 balance=4', 'created remove=1/1/2 add=1/1/2 balance=4'], 'AC8 cycle 7: each round removes and adds the same amounts (created remove=1/1/2 add=1/1/2 balance=4)');
select is(pg_temp.balance(7) || '/' || pg_temp.ledger_sum(7), '4/4', 'AC8 cycle 7: after 3 rounds the balance and the ledger sum are still 4');

-- 押す → 取消 → 押し直し を 3 回（older routine, balance 1）。家族 8 ---------------------------------------------

select pg_temp.setup1(8, 3);
select is(pg_temp.st(8, 8, 8, 8) ->> 'energy_added', '1', 'AC8 cycle 8: the first stamp is +1');
select pg_temp.spend(8, 3);
select is(pg_temp.balance(8), 1, 'AC8 cycle 8: the balance is 1 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(8)::text, true);
select set_config('t.c1', pg_temp.cyc(8), true);
select is(pg_temp.ledger_sum(8) - current_setting('t.base')::int, 0, 'AC8 cycle 8: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(8), true);
select is(pg_temp.ledger_sum(8) - current_setting('t.base')::int, 0, 'AC8 cycle 8: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(8), true);
select is(pg_temp.ledger_sum(8) - current_setting('t.base')::int, 0, 'AC8 cycle 8: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=1/0/0 add=1/0/0 balance=1', 'created remove=1/0/0 add=1/0/0 balance=1', 'created remove=1/0/0 add=1/0/0 balance=1'], 'AC8 cycle 8: each round removes and adds the same amounts (created remove=1/0/0 add=1/0/0 balance=1)');
select is(pg_temp.balance(8) || '/' || pg_temp.ledger_sum(8), '1/1', 'AC8 cycle 8: after 3 rounds the balance and the ledger sum are still 1');

-- 押す → 取消 → 押し直し を 3 回（routine created today, balance 0）。家族 9 ---------------------------------------------

select pg_temp.setup1(9, 0);
select is(pg_temp.st(9, 9, 9, 9) ->> 'energy_added', '1', 'AC8 cycle 9: the first stamp is +1');
select pg_temp.spend(9, 4);
select is(pg_temp.balance(9), 0, 'AC8 cycle 9: the balance is 0 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(9)::text, true);
select set_config('t.c1', pg_temp.cyc(9), true);
select is(pg_temp.ledger_sum(9) - current_setting('t.base')::int, 0, 'AC8 cycle 9: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(9), true);
select is(pg_temp.ledger_sum(9) - current_setting('t.base')::int, 0, 'AC8 cycle 9: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(9), true);
select is(pg_temp.ledger_sum(9) - current_setting('t.base')::int, 0, 'AC8 cycle 9: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=0/0/0 add=0/0/0 balance=0', 'created remove=0/0/0 add=0/0/0 balance=0', 'created remove=0/0/0 add=0/0/0 balance=0'], 'AC8 cycle 9: each round removes and adds the same amounts (created remove=0/0/0 add=0/0/0 balance=0)');
select is(pg_temp.balance(9) || '/' || pg_temp.ledger_sum(9), '0/0', 'AC8 cycle 9: after 3 rounds the balance and the ledger sum are still 0');

-- 押す → 取消 → 押し直し を 3 回（routine created today, enough balance）。家族 10 ---------------------------------------------

select pg_temp.setup1(10, 0);
select is(pg_temp.st(10, 10, 10, 10) ->> 'energy_added', '1', 'AC8 cycle 10: the first stamp is +1');
select is(pg_temp.balance(10), 4, 'AC8 cycle 10: the balance is 4 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(10)::text, true);
select set_config('t.c1', pg_temp.cyc(10), true);
select is(pg_temp.ledger_sum(10) - current_setting('t.base')::int, 0, 'AC8 cycle 10: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(10), true);
select is(pg_temp.ledger_sum(10) - current_setting('t.base')::int, 0, 'AC8 cycle 10: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(10), true);
select is(pg_temp.ledger_sum(10) - current_setting('t.base')::int, 0, 'AC8 cycle 10: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=1/1/2 add=1/1/2 balance=4', 'created remove=1/1/2 add=1/1/2 balance=4', 'created remove=1/1/2 add=1/1/2 balance=4'], 'AC8 cycle 10: each round removes and adds the same amounts (created remove=1/1/2 add=1/1/2 balance=4)');
select is(pg_temp.balance(10) || '/' || pg_temp.ledger_sum(10), '4/4', 'AC8 cycle 10: after 3 rounds the balance and the ledger sum are still 4');

-- 押す → 取消 → 押し直し を 3 回（routine created today, balance 1）。家族 11 ---------------------------------------------

select pg_temp.setup1(11, 0);
select is(pg_temp.st(11, 11, 11, 11) ->> 'energy_added', '1', 'AC8 cycle 11: the first stamp is +1');
select pg_temp.spend(11, 3);
select is(pg_temp.balance(11), 1, 'AC8 cycle 11: the balance is 1 before the cycles');
select set_config('t.base', pg_temp.ledger_sum(11)::text, true);
select set_config('t.c1', pg_temp.cyc(11), true);
select is(pg_temp.ledger_sum(11) - current_setting('t.base')::int, 0, 'AC8 cycle 11: the ledger sum grows by 0 after round 1');
select set_config('t.c2', pg_temp.cyc(11), true);
select is(pg_temp.ledger_sum(11) - current_setting('t.base')::int, 0, 'AC8 cycle 11: the ledger sum grows by 0 after round 2');
select set_config('t.c3', pg_temp.cyc(11), true);
select is(pg_temp.ledger_sum(11) - current_setting('t.base')::int, 0, 'AC8 cycle 11: the ledger sum grows by 0 after round 3');
select is(array[current_setting('t.c1'), current_setting('t.c2'), current_setting('t.c3')], array['created remove=1/0/0 add=1/0/0 balance=1', 'created remove=1/0/0 add=1/0/0 balance=1', 'created remove=1/0/0 add=1/0/0 balance=1'], 'AC8 cycle 11: each round removes and adds the same amounts (created remove=1/0/0 add=1/0/0 balance=1)');
select is(pg_temp.balance(11) || '/' || pg_temp.ledger_sum(11), '1/1', 'AC8 cycle 11: after 3 rounds the balance and the ledger sum are still 1');

-- D-507 (2): 昨日までに作ったやることを 押す（+1）→ 使う → 取消（引けない）→ 押し直し（+0）→ 取消 → 押す、とくり返しても +0 のまま。家族 12
select pg_temp.setup1(12);
select is(pg_temp.st(12, 12, 12, 12) ->> 'energy_added', '1', 'D-507: the first stamp is +1');
select pg_temp.spend(12, 4);
select set_config('t.base', pg_temp.ledger_sum(12)::text, true);
select is(pg_temp.un(12, pg_temp.cur(12)) ->> 'energy_removed', '0', 'D-507: the cancel removes nothing (all of it was spent)');
select set_config('t.s', pg_temp.st(12, 12, 12, 12)::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'D-507: the restamp is created (the stamp stays and counts)');
select is(pg_temp.add(current_setting('t.s')::jsonb), '0/0/0', 'D-507: the restamp is +0 (the bonuses are also +0)');
select is(pg_temp.active_bonuses(12), 'member:12,family', 'D-507: the bonus rows are active again');
select is(pg_temp.un(12, pg_temp.cur(12)) ->> 'energy_removed', '0', 'D-507: canceling the +0 stamp removes nothing');
select is(pg_temp.add(pg_temp.st(12, 12, 12, 12)), '0/0/0', 'D-507: the next restamp is +0 again');
select is(pg_temp.un(12, pg_temp.cur(12)) ->> 'energy_removed', '0', 'D-507: canceling again removes nothing');
select is(pg_temp.add(pg_temp.st(12, 12, 12, 12)), '0/0/0', 'D-507: and the next stamp is +0 again');
select is(pg_temp.ledger_sum(12) - current_setting('t.base')::int, 0, 'D-507: the ledger sum did not grow at all');
select is(pg_temp.balance(12), 0, 'D-507: the balance is still 0');
select is((select count(*) from public.energy_ledger where family_id = pg_temp.fid(12) and reason in ('stamp', 'unstamp') and ref_id <> (select id from public.stamps where family_id = pg_temp.fid(12))), 1::bigint,
  'D-507: no ledger row was written for the +0 stamps (only the first stamp has rows)');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
