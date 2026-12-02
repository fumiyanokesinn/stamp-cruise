-- E-012-be-3: 「作る → 押す → アーカイブ」のくり返しでエネルギーが増えない（受入条件 16。D-501）
-- E-011 の create_routine・archive_routine と stamp を使う。契約は D-207 (d)・D-506・D-507。
-- 自分の家族をファイル内で作る（D-201）。家族の day_start_hour は今の時刻 +12 時間にして、日付の切り替えをまたがない。
-- 押印の分は、reason が stamp・unstamp の台帳の行の合計で見る（ボーナスは含めない）。
-- 2 接続から同時に送る分は E-012_concurrency.sql
begin;
create extension if not exists pgtap with schema extensions;
select plan(40);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0129100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0129200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0129300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

create function pg_temp.mkfam(p_f integer) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 loop family ' || p_f, 'Asia/Tokyo',
          (extract(hour from now() at time zone 'Asia/Tokyo')::int + 12) % 24);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer) returns void language plpgsql as $$
begin
  insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e0129-u' || p_m || '@example.test');
  insert into public.members (id, family_id, user_id, display_name, icon, role, created_at)
  values (pg_temp.mid(p_m), pg_temp.fid(p_f), pg_temp.uid(p_m), 'm' || p_m, 'preset1', 'adult',
          timestamptz '2026-11-01 00:00+09' + p_m * interval '1 minute');
end;
$$;
create function pg_temp.today(p_f integer) returns date language sql as $$
  select private.family_date(pg_temp.fid(p_f), now());
$$;
create function pg_temp.rule(p_f integer, p_freq text) returns jsonb language sql as $$
  select private.rule_json(p_freq, 1, null, null, null, null, null, pg_temp.today(p_f), null, null);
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

-- やることの名前 → id
create temp table rt (name text primary key, id uuid not null);
create function pg_temp.r(p_name text) returns uuid language sql as $$ select id from pg_temp.rt where name = p_name $$;

create function pg_temp.cr(p_user integer, p_f integer, p_name text, p_assignees integer[], p_rule jsonb default null)
returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  v_result := pg_temp.call(p_user, format('select public.create_routine(%L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::uuid[], null)',
    pg_temp.fid(p_f), gen_random_uuid(), 'r', 'sun', coalesce(p_rule, pg_temp.rule(p_f, 'daily')),
    (select array_agg(pg_temp.mid(a)) from unnest(p_assignees) a)));
  insert into pg_temp.rt values (p_name, (v_result -> 'routine' ->> 'id')::uuid);
  return v_result;
end;
$$;
create function pg_temp.arc(p_user integer, p_name text) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.archive_routine(%L::uuid)', pg_temp.r(p_name)));
$$;
create function pg_temp.stamp_sql(p_f integer, p_name text, p_member integer) returns text language sql as $$
  select format('select public.stamp(%L::uuid, %L::uuid, %L::date, %L::uuid)',
    pg_temp.r(p_name), pg_temp.mid(p_member), pg_temp.today(p_f), gen_random_uuid());
$$;
create function pg_temp.stm(p_user integer, p_f integer, p_name text, p_member integer) returns jsonb language sql as $$
  select pg_temp.call(p_user, pg_temp.stamp_sql(p_f, p_name, p_member));
$$;
create function pg_temp.un(p_user integer, p_stamp uuid) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.unstamp(%L::uuid)', p_stamp));
$$;

-- 条件 0 (f) の方法で残高を使う: 台帳に test_spend の行を足し、同じ額だけ残高を減らす
create function pg_temp.spend(p_f integer, p_amount integer) returns void language plpgsql as $$
begin
  insert into public.energy_ledger (family_id, amount, reason, ref_id) values (pg_temp.fid(p_f), -p_amount, 'test_spend', null);
  update public.family_state set energy_balance = energy_balance - p_amount where family_id = pg_temp.fid(p_f);
end;
$$;

-- 1 回: 作る → 押す → (残高を使う) → アーカイブ。押した結果（stamp の戻り値）を返す
create function pg_temp.rnd(p_user integer, p_f integer, p_name text, p_assignee integer, p_rule jsonb default null,
  p_spend integer default 0) returns jsonb language plpgsql as $$
declare
  v_stamp jsonb;
begin
  perform pg_temp.cr(p_user, p_f, p_name, array[p_assignee], p_rule);
  v_stamp := pg_temp.stm(p_user, p_f, p_name, p_assignee);
  if p_spend > 0 then
    perform pg_temp.spend(p_f, p_spend);
  end if;
  perform pg_temp.arc(p_user, p_name);
  return v_stamp;
end;
$$;

create function pg_temp.balance(p_f integer) returns integer language sql as $$
  select energy_balance from public.family_state where family_id = pg_temp.fid(p_f);
$$;
-- 押印の分（reason が stamp・unstamp の台帳の合計）
create function pg_temp.ssum(p_f integer) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger
  where family_id = pg_temp.fid(p_f) and reason in ('stamp', 'unstamp');
$$;
create function pg_temp.lsum(p_f integer, p_reason text) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger
  where family_id = pg_temp.fid(p_f) and reason = p_reason;
$$;
create function pg_temp.ledger_mismatch() returns bigint language sql as $$
  select count(*) from public.family_state s
  join public.families f on f.id = s.family_id
  where f.name like 'e012 loop family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1: 大人 1 人（経路 1・2）。家族 2: 大人 3 人（ア）。家族 3〜6: 大人 1 人（イ〜オ）
select pg_temp.mkfam(n) from generate_series(1, 6) n;
select pg_temp.mkmem(1, 1);
select pg_temp.mkmem(2, 2);
select pg_temp.mkmem(2, 3);
select pg_temp.mkmem(2, 4);
select pg_temp.mkmem(3, 5);
select pg_temp.mkmem(4, 6);
select pg_temp.mkmem(5, 7);
select pg_temp.mkmem(6, 8);

-- 経路 1: 大人 1 人の家族で、作る → 押す → アーカイブを 3 回 ------------------------------------------
select set_config('t.p1', pg_temp.rnd(1, 1, 'p1-1', 1)::text, true);
select is(current_setting('t.p1')::jsonb ->> 'outcome', 'created', 'AC16 route 1: round 1 is created');
select is(pg_temp.balance(1), 4, 'AC16 route 1: the balance after round 1 is 4 (stamp 1 + member 1 + family 2)');
select set_config('t.p2', pg_temp.rnd(1, 1, 'p1-2', 1)::text, true);
select is(current_setting('t.p2')::jsonb ->> 'outcome', 'created', 'AC16 route 1: round 2 is created');
select is(pg_temp.balance(1), 4, 'AC16 route 1: the balance after round 2 is still 4');
select set_config('t.p3', pg_temp.rnd(1, 1, 'p1-3', 1)::text, true);
select is(current_setting('t.p3')::jsonb ->> 'outcome', 'created', 'AC16 route 1: round 3 is created');
select is(pg_temp.balance(1), 4, 'AC16 route 1: the balance after round 3 is still 4');
select is(pg_temp.ssum(1), 1, 'AC16 route 1: the stamp part (stamp + unstamp) is +1 in total');
select is(
  (select count(*) from public.routines where family_id = pg_temp.fid(1) and archived_at is null), 0::bigint,
  'AC16 route 1: no open routine is left'
);

-- 経路 2: 2099-12-31 の once は SC002 で、残高は 4 のまま --------------------------------------------
select pg_temp.cr(1, 1, 'p2-once', array[1], private.rule_json('once', 1, null, null, null, null, null, date '2099-12-31', null, null));
select is(
  pg_temp.err(1, pg_temp.stamp_sql(1, 'p2-once', 1)), 'SC002 not_assignable not_scheduled',
  'AC16 route 2: stamping a once of 2099-12-31 is SC002 not_scheduled'
);
select is(pg_temp.balance(1), 4, 'AC16 route 2: the balance stays 4');
select is(pg_temp.ssum(1), 1, 'AC16 route 2: the stamp part stays +1');
select is((select count(*) from public.stamps where routine_id = pg_temp.r('p2-once')), 0::bigint, 'AC16 route 2: no stamp was written');

-- (ア) 家族 3 人で、毎回担当者を変える。個人のボーナスは 1 人 1 回ずつ付いてよいが、押印の分は +1 のまま、家族のボーナスは 1 回 --------
select string_agg(pg_temp.rnd(2, 2, 'a-' || n, 1 + n)::text::jsonb ->> 'outcome', ',' order by n) as outcomes
from generate_series(1, 3) n \gset
select is(:'outcomes'::text, 'created,created,created', 'AC16 (a): all three rounds are created');
select is(pg_temp.ssum(2), 1, 'AC16 (a): the stamp part is +1 in total');
select is(
  (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(2) and kind = 'member' and canceled_at is null
     and member_id in (pg_temp.mid(2), pg_temp.mid(3), pg_temp.mid(4))), 3::bigint,
  'AC16 (a): each of the three people has one member bonus'
);
select is(pg_temp.lsum(2, 'bonus_member'), 3, 'AC16 (a): the member bonuses are +3 in total (+1 each, not twice)');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(2) and kind = 'family'), 1::bigint,
  'AC16 (a): one family bonus row');
select is(pg_temp.lsum(2, 'bonus_family'), 2, 'AC16 (a): the family bonus is +2 once');
select is(pg_temp.balance(2), 6, 'AC16 (a): the balance is 1 + 3 + 2');

-- (イ) 押すたびに残高を使う -------------------------------------------------------------------------
select string_agg(pg_temp.rnd(5, 3, 'b-' || n, 5, null, 1)::text::jsonb ->> 'outcome', ',' order by n) as outcomes
from generate_series(1, 3) n \gset
select is(:'outcomes'::text, 'created,created,created', 'AC16 (b): all three rounds are created');
select is(pg_temp.ssum(3), 1, 'AC16 (b): the stamp part is +1 in total although the balance is spent each time');
select is(
  (select sum(amount)::integer from public.energy_ledger where family_id = pg_temp.fid(3) and reason <> 'test_spend'), 4,
  'AC16 (b): all earnings are 4 (stamp 1 + member 1 + family 2)'
);
select is(pg_temp.balance(3), 1, 'AC16 (b): the balance is 4 earned - 3 spent');

-- (ウ) 押す → 残高を使う → 取消（引けない）→ アーカイブ → 新しいやることを押す -------------------------------------
select pg_temp.cr(6, 4, 'c-1', array[6]);
select set_config('t.c1', pg_temp.stm(6, 4, 'c-1', 6)::text, true);
select pg_temp.spend(4, 4);
select set_config('t.c1u', pg_temp.un(6, (current_setting('t.c1')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.c1u')::jsonb ->> 'outcome', 'canceled', 'AC16 (c): the cancel is canceled');
select is(current_setting('t.c1u')::jsonb ->> 'energy_removed', '0', 'AC16 (c): nothing could be taken back (the balance was spent)');
select is(current_setting('t.c1u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(6), 'energy_removed', 0),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 0)),
  'AC16 (c): both bonuses are revoked but nothing was taken back');
select pg_temp.arc(6, 'c-1');
select pg_temp.cr(6, 4, 'c-2', array[6]);
select set_config('t.c2', pg_temp.stm(6, 4, 'c-2', 6)::text, true);
select is(current_setting('t.c2')::jsonb ->> 'energy_added', '0', 'AC16 (c): the new routine is +0 (the earlier +1 stays)');
select is(current_setting('t.c2')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(6), 'energy_added', 0),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 0)),
  'AC16 (c): the bonuses come back as stars only (+0, the part that could not be taken back is not added again)');
select is(pg_temp.ssum(4), 1, 'AC16 (c): the stamp part is +1 in total');
select is(pg_temp.lsum(4, 'bonus_member') + pg_temp.lsum(4, 'bonus_family'), 3, 'AC16 (c): the bonuses are +3 in total (not paid twice)');
select is(pg_temp.balance(4), 0, 'AC16 (c): the balance is 4 earned - 4 spent');

-- (エ) anytime で作る -------------------------------------------------------------------------------
select string_agg(pg_temp.rnd(7, 5, 'd-' || n, 7, pg_temp.rule(5, 'anytime'))::text::jsonb ->> 'outcome', ',' order by n) as outcomes
from generate_series(1, 3) n \gset
select is(:'outcomes'::text, 'created,created,created', 'AC16 (d): all three anytime rounds are created');
select is(pg_temp.ssum(5), 1, 'AC16 (d): the stamp part is +1 in total');
select is(pg_temp.balance(5), 1, 'AC16 (d): the balance is 1 (anytime has no bonus)');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(5)), 0::bigint, 'AC16 (d): no bonus row (anytime is not counted)');

-- (オ) 2 件作っておき、1 件目を押す → アーカイブ → 2 件目を押す -------------------------------------------------
select pg_temp.cr(8, 6, 'e-1', array[8]);
select pg_temp.cr(8, 6, 'e-2', array[8]);
select set_config('t.e1', pg_temp.stm(8, 6, 'e-1', 8)::text, true);
select pg_temp.arc(8, 'e-1');
select set_config('t.e2', pg_temp.stm(8, 6, 'e-2', 8)::text, true);
select is(current_setting('t.e1')::jsonb ->> 'energy_added' || ',' || (current_setting('t.e2')::jsonb ->> 'energy_added'), '1,0',
  'AC16 (e): the first stamp is +1 and the second is +0');
select is(pg_temp.ssum(6), 1, 'AC16 (e): the stamp part is +1 in total');
select is(
  (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(6) and canceled_at is null), 2::bigint,
  'AC16 (e): one member bonus and one family bonus'
);
select is(pg_temp.balance(6), 4, 'AC16 (e): the balance is 1 + 1 + 2');

-- 台帳の合計 = 残高 ------------------------------------------------------------------------------
select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
