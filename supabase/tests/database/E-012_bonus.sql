-- E-012-be-1: 全達成ボーナス（受入条件 2・3・4。D-207 (b)・(d)）
-- 自分の家族をファイル内で作る（D-201）。やることは 3 日前に作った毎日にして、押印の額（D-506）を +1 に揃える
begin;
create extension if not exists pgtap with schema extensions;
select plan(29);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0127100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0127200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0127300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e0127400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（Asia/Tokyo。切り替え時刻は引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e0127 family ' || p_f, 'Asia/Tokyo', p_day_start);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer, p_adult boolean) returns void language plpgsql as $$
begin
  if p_adult then
    insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e0127-u' || p_m || '@example.test');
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
  where f.name like 'e012 e0127 family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1: 大人 1（A）・大人 2（B）・こども（C）・大人 4（D。今日の予定が 0 件）。大人 1 が全員の分を押す
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, true);
select pg_temp.mkmem(1, 3, false);
select pg_temp.mkmem(1, 4, true);
-- r1・r2 は A、r3 は B、r4（いつでも）は A、r5 は C
select pg_temp.mk(1, 1, array[1]);
select pg_temp.mk(1, 2, array[1]);
select pg_temp.mk(1, 3, array[2]);
select pg_temp.mk(1, 4, array[1], pg_temp.rule('anytime', pg_temp.today(1) - 10));
select pg_temp.mk(1, 5, array[3]);

-- 家族 2: 大人 5（X）・こども 6（Y）。X はいつでも 1 件だけ。Y は後で「1 回」を足す
select pg_temp.mkfam(2);
select pg_temp.mkmem(2, 5, true);
select pg_temp.mkmem(2, 6, false);
select pg_temp.mk(2, 11, array[5], pg_temp.rule('anytime', pg_temp.today(2) - 10));

-- 条件 2: 個人の全達成 --------------------------------------------------------
select set_config('t.s1', pg_temp.st(1, 1, 1, 1)::text, true);
select is(current_setting('t.s1')::jsonb ->> 'outcome', 'created', 'AC2: the first of two scheduled pairs is created');
select is(current_setting('t.s1')::jsonb -> 'bonuses', '[]'::jsonb, 'AC2: no bonus while the person still has an unstamped pair');

-- いつでも（anytime）の押印は判定に入らない
select set_config('t.s2', pg_temp.st(1, 1, 4, 1)::text, true);
select is(current_setting('t.s2')::jsonb -> 'bonuses', '[]'::jsonb, 'AC2: stamping an anytime pair does not make the person all done');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1)), 0::bigint,
  'AC2: no daily_bonuses row yet (anytime is not counted)');

-- 最後の 1 つで個人のボーナス（台帳 +1・残高 +1）
select set_config('t.s3', pg_temp.st(1, 1, 2, 1)::text, true);
select is(current_setting('t.s3')::jsonb -> 'bonuses',
  jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_added', 1)),
  'AC2: the last pair gives the member bonus (+1)');
select is(current_setting('t.s3')::jsonb ->> 'energy_added', '1', 'AC2: energy_added is the stamp only (the bonus is separate)');
select is((current_setting('t.s3')::jsonb ->> 'energy_balance')::int, 4, 'AC2: balance is 3 stamps + 1 bonus');
select results_eq(
  $$ select b.kind, b.member_id, b.date, b.canceled_at is null
     from public.daily_bonuses b where b.family_id = 'e0127300-0000-4000-8000-000000000001' $$,
  $$ select 'member'::text, 'e0127200-0000-4000-8000-000000000001'::uuid, pg_temp.today(1), true $$,
  'AC2: one daily_bonuses row for the person and the day'
);
select results_eq(
  $$ select l.amount, l.reason, l.ref_id = (select b.id from public.daily_bonuses b where b.family_id = l.family_id)
     from public.energy_ledger l where l.family_id = 'e0127300-0000-4000-8000-000000000001' and l.reason = 'bonus_member' $$,
  $$ values (1, 'bonus_member'::text, true) $$,
  'AC2: one ledger row of +1 whose ref_id is the daily_bonuses row'
);
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1) and member_id = pg_temp.mid(4)), 0::bigint,
  'AC2: a person with no scheduled pair gets no bonus');

-- 条件 3: 家族の全達成 --------------------------------------------------------
-- 大人 1 が大人 2 の分を押す → B の個人のボーナスだけ（C がまだ）
select set_config('t.s4', pg_temp.st(1, 1, 3, 2)::text, true);
select is(current_setting('t.s4')::jsonb -> 'bonuses',
  jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(2), 'energy_added', 1)),
  'AC3: B is all done but the family is not (C is not)');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1) and kind = 'family'), 0::bigint,
  'AC3: no family bonus yet');

-- 大人が子どもの分を押す → 子どもの個人 → 家族の順
select set_config('t.s5', pg_temp.st(1, 1, 5, 3)::text, true);
select is(current_setting('t.s5')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(3), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'AC2/AC3: an adult stamping for the child gives the child bonus (+1), then the family bonus (+2)');
select results_eq(
  $$ select b.member_id is null, b.date, b.canceled_at is null
     from public.daily_bonuses b where b.family_id = 'e0127300-0000-4000-8000-000000000001' and b.kind = 'family' $$,
  $$ select true, pg_temp.today(1), true $$,
  'AC3: one family daily_bonuses row'
);
select results_eq(
  $$ select l.amount, l.ref_id = (select b.id from public.daily_bonuses b where b.family_id = l.family_id and b.kind = 'family')
     from public.energy_ledger l where l.family_id = 'e0127300-0000-4000-8000-000000000001' and l.reason = 'bonus_family' $$,
  $$ values (2, true) $$,
  'AC3: one ledger row of +2 whose ref_id is the family row'
);
select is(pg_temp.balance(1), 10, 'AC3: balance is 5 stamps + 3 member bonuses + 2');

-- 条件 4: 重複 ----------------------------------------------------------------
select set_config('t.before', pg_temp.snap(1), true);
select is(pg_temp.st(1, 1, 5, 3, (current_setting('t.s5')::jsonb -> 'stamp' ->> 'client_id')::uuid) ->> 'outcome', 'replayed',
  'AC4: a resend is replayed');
select is(pg_temp.st(1, 1, 5, 3, (current_setting('t.s5')::jsonb -> 'stamp' ->> 'client_id')::uuid) -> 'bonuses', '[]'::jsonb,
  'AC4: a replay has no new bonuses');
select is(pg_temp.st(1, 1, 5, 3) ->> 'outcome', 'duplicate', 'AC4: another client_id on the same pair is duplicate');
select is(pg_temp.st(1, 1, 5, 3) -> 'bonuses', '[]'::jsonb, 'AC4: a duplicate has no new bonuses');
select is(pg_temp.snap(1), current_setting('t.before'), 'AC4: replay and duplicate change no ledger, balance or daily_bonuses');

-- 付いている個人のボーナスに重ねて付かない（全達成のあとに足した予定を押す）
select pg_temp.mk(1, 6, array[1]);
select is(pg_temp.st(1, 1, 6, 1) -> 'bonuses', '[]'::jsonb, 'AC2: an active bonus is not added twice');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1) and member_id = pg_temp.mid(1)), 1::bigint,
  'AC2: still one row for the person');
select is(pg_temp.balance(1), 11, 'AC2: only the stamp (+1) was added');

-- 家族 2: 予定が 0 件の人は判定から外れる。全員 0 の日は家族のボーナスが無い。「1 回」は全達成に数える -------------
select is(pg_temp.st(5, 2, 11, 5) -> 'bonuses', '[]'::jsonb, 'AC3: nobody has a scheduled pair (only anytime): no bonus at all');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(2)), 0::bigint, 'AC3: no daily_bonuses rows when everybody has 0 pairs');
select pg_temp.mk(2, 12, array[6], pg_temp.rule('once', pg_temp.today(2)));
select is(pg_temp.st(5, 2, 12, 6) -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(6), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'AC2/AC3: a once pair counts; X (0 pairs) is left out of the family decision');
select is(pg_temp.balance(2), 5, 'AC3: balance is 2 stamps + 1 + 2');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
