-- E-012-be-1: 直接書き込みの拒否・家族の分離・内部の表と関数の非公開（受入条件 12。D-207 (a)(d)(e)）
-- 42501 は「権限が無い」「RPC の家族チェック」で共通なので message まで一致させる
begin;
create extension if not exists pgtap with schema extensions;
select plan(35);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e012a100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e012a200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e012a300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e012a400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（Asia/Tokyo。切り替え時刻は引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e012a family ' || p_f, 'Asia/Tokyo', p_day_start);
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
  where f.name like 'e012 e012a family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1: 大人 1・こども 2。r1 は大人 1 の分だけ（押すと押印・個人・家族のボーナスが付く）。家族 2: 大人 3
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, false);
select pg_temp.mk(1, 1, array[1]);
select pg_temp.mkfam(2);
select pg_temp.mkmem(2, 3, true);
select pg_temp.mk(2, 11, array[3]);

select set_config('t.s', pg_temp.st(1, 1, 1, 1)::text, true);
select set_config('t.stamp_id', current_setting('t.s')::jsonb -> 'stamp' ->> 'id', true);
select set_config('t.client', current_setting('t.s')::jsonb -> 'stamp' ->> 'client_id', true);
select pg_temp.st(3, 2, 11, 3);
select set_config('t.before1', pg_temp.snap(1), true);
select set_config('t.before2', pg_temp.snap(2), true);

-- 権限の形 ---------------------------------------------------------------------
select is((select relrowsecurity from pg_class where oid = 'public.daily_bonuses'::regclass), true, 'AC12: RLS is enabled on daily_bonuses');
select is((select relrowsecurity from pg_class where oid = 'private.stamp_cancellations'::regclass), true,
  'AC12: RLS is enabled on stamp_cancellations');
select is(
  (select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['insert', 'update', 'delete', 'truncate']) p,
     unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state',
                  'daily_bonuses']) t
   where has_table_privilege(r, 'public.' || t, p)),
  0::bigint, 'AC12: anon and authenticated have no write privilege on the 7 E-002 tables and daily_bonuses');
select is(
  (select count(*) from unnest(array['anon', 'authenticated', 'public']) r,
     unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) p
   where has_table_privilege(r, 'private.stamp_cancellations', p)),
  0::bigint, 'AC12: nobody but the owner has a privilege on private.stamp_cancellations');
select is(
  (select count(*) from pg_proc p, unnest(array['anon', 'authenticated', 'public']) r
   where p.pronamespace = 'private'::regnamespace and has_function_privilege(r, p.oid, 'execute')),
  0::bigint, 'AC12: no private function can be executed by anon, authenticated or PUBLIC');
select is(
  (select p.prosecdef and p.provolatile = 'v' and coalesce(p.proconfig, '{}') = array['search_path=""']
   from pg_proc p where p.oid = 'public.unstamp(uuid)'::regprocedure),
  true, 'AC12: unstamp is security definer, volatile and has search_path set to empty');
select is(
  (select array[has_function_privilege('anon', 'public.unstamp(uuid)', 'execute')::text,
                has_function_privilege('public', 'public.unstamp(uuid)', 'execute')::text,
                has_function_privilege('authenticated', 'public.unstamp(uuid)', 'execute')::text]),
  array['false', 'false', 'true'], 'AC12: only authenticated can execute unstamp');

-- 直接書き込みの拒否（authenticated）----------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', pg_temp.uid(1), 'role', 'authenticated')::text, true);
select throws_ok(
  format($$ insert into public.daily_bonuses (family_id, member_id, date, kind) values (%L, %L, current_date, 'member') $$,
    pg_temp.fid(1), pg_temp.mid(2)),
  '42501', 'permission denied for table daily_bonuses', 'AC12: authenticated cannot INSERT into daily_bonuses');
select throws_ok(
  format($$ update public.daily_bonuses set canceled_at = now() where family_id = %L $$, pg_temp.fid(1)),
  '42501', 'permission denied for table daily_bonuses', 'AC12: authenticated cannot UPDATE daily_bonuses');
select throws_ok(
  format($$ delete from public.daily_bonuses where family_id = %L $$, pg_temp.fid(1)),
  '42501', 'permission denied for table daily_bonuses', 'AC12: authenticated cannot DELETE from daily_bonuses');
select throws_ok($$ truncate public.daily_bonuses $$,
  '42501', 'permission denied for table daily_bonuses', 'AC12: authenticated cannot TRUNCATE daily_bonuses');
select throws_ok($$ select * from private.stamp_cancellations $$,
  '42501', 'permission denied for schema private', 'AC12: authenticated cannot read private.stamp_cancellations');
select throws_ok($$ select private.ledger_total(null, array['stamp']) $$,
  '42501', 'permission denied for schema private', 'AC12: authenticated cannot call private functions');

-- 読み取りは自分の家族だけ
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1)), 2::bigint,
  'AC12: adult 1 reads the 2 bonus rows of own family');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(2)), 0::bigint,
  'AC12: adult 1 reads no bonus rows of another family');
select is((select count(*) from public.daily_bonuses), 2::bigint, 'AC12: adult 1 reads exactly its daily_bonuses');
reset role;

set local role anon;
select is((select count(*) from public.daily_bonuses), 0::bigint, 'AC12: anon reads no daily_bonuses');
select throws_ok(format($$ select public.unstamp(%L) $$, current_setting('t.stamp_id')::uuid),
  '42501', 'permission denied for function unstamp', 'AC12: anon cannot call unstamp');
select throws_ok(format($$ select public.stamp(%L, %L, current_date, gen_random_uuid()) $$, pg_temp.rid(1), pg_temp.mid(1)),
  '42501', 'permission denied for function stamp', 'AC12: anon cannot call stamp');
reset role;

-- 別の家族・存在しない押印（42501 not_family_member。在るかどうかを教えない）---------------------
select is(pg_temp.un_err(3, current_setting('t.stamp_id')::uuid), '42501 not_family_member',
  'AC6: another family''s user cannot cancel the stamp');
select is(pg_temp.un_err(1, gen_random_uuid()), '42501 not_family_member', 'AC6: a stamp that does not exist is not_family_member');
select is(pg_temp.un_err(1, null), '22023 invalid_argument', 'unstamp: a null id is invalid_argument');
select is(pg_temp.err(3, pg_temp.stamp_sql(1, 1, 1)), '42501 not_family_member',
  'AC12: another family''s user cannot stamp for this family');
select is(pg_temp.snap(1), current_setting('t.before1'), 'AC12: rejected calls write nothing (family 1)');
select is(pg_temp.snap(2), current_setting('t.before2'), 'AC12: rejected calls write nothing (family 2)');

-- 取り消した後も別の家族には見えない
select pg_temp.un(1, current_setting('t.stamp_id')::uuid);
select set_config('t.after1', pg_temp.snap(1), true);
select is(pg_temp.un_err(3, current_setting('t.stamp_id')::uuid), '42501 not_family_member',
  'AC12: a canceled stamp is also hidden from another family (not_family_member, not replayed)');
-- 別の家族が同じ client_id を持つ生きている押印を作っても、取消は止まらない（取消の記録の client_id は unique でない）。
-- 家族 2 の押印は postgres で入れる（stamp は別の家族の client_id を SC003 で断るため）。取消の記録は家族 1 と 2 の両方に同じ client_id
select pg_temp.mk(2, 12, array[3]);
insert into public.stamps (id, family_id, routine_id, member_id, date, client_id, created_by)
values (pg_temp.rid(901), pg_temp.fid(2), pg_temp.rid(12), pg_temp.mid(3), pg_temp.today(2), current_setting('t.client')::uuid, pg_temp.mid(3));
select set_config('t.after1', pg_temp.snap(1), true);

-- 同じ client_id が両方にあるとき、再送は自分の家族の行を使う（家族 1 は取消済み、家族 2 は生きている押印）
select is(pg_temp.st(1, 1, 1, 1, current_setting('t.client')::uuid) ->> 'outcome', 'canceled',
  'stamp (4): the client_id is in both tables; family 1 resend uses its own canceled record (canceled)');
select is(pg_temp.st(3, 2, 12, 3, current_setting('t.client')::uuid) ->> 'outcome', 'replayed',
  'stamp (4): the client_id is in both tables; family 2 resend uses its own live stamp (replayed)');
select is(pg_temp.err(3, pg_temp.stamp_sql(2, 11, 3, current_setting('t.client')::uuid)), 'SC003 client_id_conflict',
  'stamp (4): family 2 using its own client_id for another pair is client_id_conflict');
select is(pg_temp.snap(1), current_setting('t.after1'), 'stamp (4): family 1 is unchanged by the other family');

-- 取消の記録が別の家族の押印と同じ client_id でも、別の家族の取消は通る
select pg_temp.mk(2, 13, array[3]);
select set_config('t.s13', pg_temp.st(3, 2, 13, 3)::text, true);
select is(pg_temp.un(3, (current_setting('t.s13')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'outcome', 'canceled',
  'AC12: family 2 cancels its stamp');
-- 家族 1 の取消の記録と同じ client_id の押印を家族 2 が取り消しても、取消の記録は 2 行（client_id は unique でない）
select is((select count(*) from private.stamp_cancellations where client_id = current_setting('t.client')::uuid), 1::bigint,
  'AC12: the canceled client_id is recorded once so far');
select is(pg_temp.un(3, pg_temp.rid(901))  ->> 'outcome', 'canceled',
  'AC12: family 2 cancels the stamp that shares family 1''s canceled client_id (the cancel is not blocked)');
select is((select count(*) from private.stamp_cancellations where client_id = current_setting('t.client')::uuid), 2::bigint,
  'AC12: the same client_id is now recorded in both families (the index is not unique)');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
