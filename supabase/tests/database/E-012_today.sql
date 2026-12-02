-- E-012-be-1: 今日の全達成の読み取り（受入条件 11。D-207 (c)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0129100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0129200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0129300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e0129400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（Asia/Tokyo。切り替え時刻は引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e0129 family ' || p_f, 'Asia/Tokyo', p_day_start);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer, p_adult boolean) returns void language plpgsql as $$
begin
  if p_adult then
    insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e0129-u' || p_m || '@example.test');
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
  where f.name like 'e012 e0129 family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1: 大人 1・大人 2（ログインする）・こども 3。r1 は 1、r2 は 2、r3 は 3 が担当。家族 2: 大人 4（別の家族）
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, true);
select pg_temp.mkmem(1, 3, false);
select pg_temp.mk(1, 1, array[1]);
select pg_temp.mk(1, 2, array[2]);
select pg_temp.mk(1, 3, array[3]);
select pg_temp.mkfam(2);
select pg_temp.mkmem(2, 4, true);
select pg_temp.mk(2, 11, array[4]);

-- get_today を読む（大人 1 が家族 1 を、大人 4 が家族 2 を）
create function pg_temp.gt(p_user integer, p_f integer, p_at text default 'now()') returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.get_today(%L, %s)', pg_temp.fid(p_f), p_at));
$$;
-- 家族 1 の all_done の期待値（メンバーは 1・2・3 の順）
create function pg_temp.expect(p_family boolean, p_1 boolean, p_2 boolean, p_3 boolean) returns jsonb language sql as $$
  select jsonb_build_object('family', p_family, 'members', jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.mid(1), 'all_done', p_1),
    jsonb_build_object('member_id', pg_temp.mid(2), 'all_done', p_2),
    jsonb_build_object('member_id', pg_temp.mid(3), 'all_done', p_3)));
$$;

-- 形: 今ある項目は変わらず、all_done が増える
select is((select array_agg(k order by k) from jsonb_object_keys(pg_temp.gt(1, 1)) k), array['all_done', 'date', 'rows'],
  'AC11: get_today has date, rows and all_done');
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(false, false, false, false),
  'AC11: nobody is all done at first; members are every member of the family in the fixed order');
select is(jsonb_array_length(pg_temp.gt(1, 1) -> 'rows'), 3, 'AC11: the 3 rows are unchanged');

-- 押印のあとに読み直すと変わる -------------------------------------------------
select pg_temp.st(1, 1, 1, 1);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(false, true, false, false),
  'AC11: member 1 becomes all done after the last pair is stamped');
select pg_temp.st(1, 1, 2, 2);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(false, true, true, false), 'AC11: member 2 becomes all done');
select set_config('t.s3', pg_temp.st(1, 1, 3, 3)::text, true);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(true, true, true, true),
  'AC11: the child and the family become all done (an adult stamped for the child)');
select is((select r -> 'assignees' -> 0 ->> 'stamp_id' from jsonb_array_elements(pg_temp.gt(1, 1) -> 'rows') r
           where r ->> 'routine_id' = pg_temp.rid(3)::text),
  current_setting('t.s3')::jsonb -> 'stamp' ->> 'id', 'AC11: rows still show the stamp id');

-- やることの編集（足す）だけでは変わらない（D-041）
select pg_temp.mk(1, 4, array[1]);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(true, true, true, true),
  'AC11: adding a pair for member 1 does not change all_done');

-- 日が違えば（p_at）その日のボーナスは無い
select is(pg_temp.gt(1, 1, 'now() + interval ''1 day''') -> 'all_done', pg_temp.expect(false, false, false, false),
  'AC11: the next day has no bonus');

-- 取消のあとに読み直すと変わる ---------------------------------------------------
select pg_temp.un(2, (current_setting('t.s3')::jsonb -> 'stamp' ->> 'id')::uuid);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(false, true, true, false),
  'AC11: canceling the child''s stamp clears the child and the family');
-- 足したやること（r4）はまだ押していないので、子どもを押し直してもメンバー 1 が全達成でない間は家族は付かない
select pg_temp.st(1, 1, 3, 3);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(false, true, true, true),
  'AC11: stamping the child again brings the child back; the family waits for member 1''s new pair');
select pg_temp.st(1, 1, 4, 1);
select is(pg_temp.gt(1, 1) -> 'all_done', pg_temp.expect(true, true, true, true),
  'AC11: the family comes back when every person is all done');

-- 別の家族の全達成は混ざらない
select is(pg_temp.gt(4, 2) -> 'all_done',
  jsonb_build_object('family', false, 'members', jsonb_build_array(jsonb_build_object('member_id', pg_temp.mid(4), 'all_done', false))),
  'AC11: another family is not affected');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
