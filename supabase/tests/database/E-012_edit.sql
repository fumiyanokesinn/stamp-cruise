-- E-012-be-2: 編集とボーナス（受入条件 9。D-041・D-071・D-207 (d)）
-- ルーティンの編集は本物の RPC（create_routine・update_routine・archive_routine）で行う。自分の家族をファイル内で作る（D-201）
-- 編集ではボーナスを付け外ししない。付くのも取り消されるのも、押印・取消のときだけ
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e012b100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e012b200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e012b300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e012b400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（切り替え時刻・タイムゾーンは引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4, p_tz text default 'Asia/Tokyo') returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e012b family ' || p_f, p_tz, p_day_start);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer, p_adult boolean) returns void language plpgsql as $$
begin
  if p_adult then
    insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e012b-u' || p_m || '@example.test');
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
  where f.name like 'e012 e012b family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;
-- 「エネルギーを使った状態」を作る（D-207 (f)。台帳に test_spend を足し、残高を同じだけ減らす）
create function pg_temp.spend(p_f integer, p_amount integer) returns void language plpgsql as $$
begin
  insert into public.energy_ledger (family_id, amount, reason, ref_id) values (pg_temp.fid(p_f), -p_amount, 'test_spend', null);
  update public.family_state set energy_balance = energy_balance - p_amount where family_id = pg_temp.fid(p_f);
end;
$$;

-- 編集の補助。ルーティンの編集は本物の RPC（create_routine・update_routine・archive_routine）で行う
create function pg_temp.arr(p_ints integer[]) returns uuid[] language sql as $$
  select coalesce(array_agg(pg_temp.mid(a) order by a), '{}') from unnest(p_ints) a;
$$;
-- やることを足す。作った日だけ 3 日前にして、今日作ったやることの額の決まり（D-506）を避ける。新しい id を返す
create function pg_temp.addr(p_user integer, p_f integer, p_assignees integer[], p_rule jsonb default null) returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  v_id := (pg_temp.call(p_user, format('select public.create_routine(%L, gen_random_uuid(), %L, %L, %L::jsonb, %L::uuid[])',
    pg_temp.fid(p_f), 'new', 'drop', coalesce(p_rule, pg_temp.rule('daily', pg_temp.today(p_f) - 10)),
    pg_temp.arr(p_assignees))) -> 'routine' ->> 'id')::uuid;
  update public.routines set created_at = now() - interval '3 days' where id = v_id;
  return v_id;
end;
$$;
-- 担当者・規則を編集する（名前・アイコンはそのまま）
create function pg_temp.upd(p_user integer, p_routine uuid, p_assignees integer[], p_rule jsonb) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.update_routine(%L, %L, %L, %L::jsonb, %L::uuid[])',
    p_routine, 'edited', 'drop', p_rule, pg_temp.arr(p_assignees)));
$$;
create function pg_temp.arch(p_user integer, p_routine uuid) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.archive_routine(%L)', p_routine));
$$;
-- 組を押す（やることは id で渡す）
create function pg_temp.sr(p_user integer, p_f integer, p_routine uuid, p_member integer) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.stamp(%L, %L, %L, %L)', p_routine, pg_temp.mid(p_member),
    pg_temp.today(p_f), gen_random_uuid()));
$$;
create function pg_temp.sid(p_stamp jsonb) returns uuid language sql as $$
  select (p_stamp -> 'stamp' ->> 'id')::uuid;
$$;

-- 家族 1: 全達成のあとにやることを足す（D-041・Q-025 = D-071）。大人 1・大人 2
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, true);
select pg_temp.mk(1, 1, array[1]);
select set_config('t.s1', pg_temp.sr(1, 1, pg_temp.rid(1), 1)::text, true);
select is(current_setting('t.s1')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'setup: the only pair is stamped, so the member and the family bonuses are given');
select is(pg_temp.balance(1), 4, 'setup: balance is stamp 1 + member 1 + family 2');

-- やることを足す（今日の予定のやることが 1 つ増える）。ボーナスは取り消されない
select set_config('t.before', pg_temp.snap(1), true);
select set_config('t.r2', pg_temp.addr(1, 1, array[1])::text, true);
select is(pg_temp.snap(1), current_setting('t.before'), 'AC9: adding a routine changes no ledger, balance or bonus row');
select is(pg_temp.active_bonuses(1), 'member:1,family', 'AC9: the member and the family bonuses are still active (D-041)');

-- 新しい組を押しても、個人のボーナスは重ねて付かない（家族も重ねない）
select set_config('t.s2', pg_temp.sr(1, 1, current_setting('t.r2')::uuid, 1)::text, true);
select is(current_setting('t.s2')::jsonb ->> 'outcome', 'created', 'AC9: the new pair can be stamped');
select is(current_setting('t.s2')::jsonb ->> 'energy_added', '1', 'AC9: the stamp itself is +1');
select is(current_setting('t.s2')::jsonb -> 'bonuses', '[]'::jsonb, 'AC9: the member bonus is not given twice (and nor is the family bonus)');
select is(pg_temp.balance(1), 5, 'AC9: balance is 4 + 1');
select is((select count(*) from public.daily_bonuses where family_id = pg_temp.fid(1)), 2::bigint, 'AC9: still two daily_bonuses rows');

-- 古い組を取り消す → その時点で全達成でないので、個人も家族も取り消される
select set_config('t.u', pg_temp.un(2, pg_temp.sid(current_setting('t.s1')::jsonb))::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC9: the old pair is canceled (by the other adult)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'AC9: the member bonus is revoked because the person is not all done now (and so is the family bonus)');
select is(pg_temp.active_bonuses(1), '-', 'AC9: no bonus is active');
select is(pg_temp.balance(1), 1, 'AC9: balance is 5 - 1 - 1 - 2 = 1 (the new pair''s stamp remains)');

-- 家族 2: アーカイブでそろっただけでは付かない。次の押印（取消 → 押し直し）で付く
select pg_temp.mkfam(2);
select pg_temp.mkmem(2, 11, true);
select pg_temp.mk(2, 21, array[11]);
select pg_temp.mk(2, 22, array[11]);
select set_config('t.s', pg_temp.sr(11, 2, pg_temp.rid(21), 11)::text, true);
select is(current_setting('t.s')::jsonb -> 'bonuses', '[]'::jsonb, 'setup: one of two pairs is stamped, so no bonus');
select is(pg_temp.balance(2), 1, 'setup: balance is 1');
select set_config('t.before', pg_temp.snap(2), true);
select is(pg_temp.arch(11, pg_temp.rid(22)) ->> 'outcome', 'archived', 'AC9: the unstamped routine is archived (the person is all done now)');
select is(pg_temp.snap(2), current_setting('t.before'), 'AC9: archiving gives no bonus (nothing is written)');
select is(pg_temp.active_bonuses(2), '-', 'AC9: no bonus is active after the edit alone');
select set_config('t.u', pg_temp.un(11, pg_temp.sid(current_setting('t.s')::jsonb))::text, true);
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'AC9: canceling the stamp revokes nothing (there was no bonus)');
select is(pg_temp.balance(2), 0, 'AC9: balance is back to 0');
select set_config('t.s', pg_temp.sr(11, 2, pg_temp.rid(21), 11)::text, true);
select is(current_setting('t.s')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(11), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'AC9: the next stamp gives the bonuses (the archived pair is out of the count)');
select is(pg_temp.balance(2), 4, 'AC9: balance is stamp 1 + member 1 + family 2');

-- 家族 3: 担当者の変更でそろっただけでは付かない。次の押印で付く。大人 21・大人 22
select pg_temp.mkfam(3);
select pg_temp.mkmem(3, 21, true);
select pg_temp.mkmem(3, 22, true);
select pg_temp.mk(3, 31, array[21]);
select pg_temp.mk(3, 32, array[21]);
select pg_temp.sr(21, 3, pg_temp.rid(31), 21);
select is(pg_temp.balance(3), 1, 'setup: one of two pairs of 21 is stamped (balance 1, no bonus)');
select set_config('t.before', pg_temp.snap(3), true);
select is(pg_temp.upd(21, pg_temp.rid(32), array[22], pg_temp.rule('daily', pg_temp.today(3) - 10)) -> 'routine' -> 'assignee_ids',
  jsonb_build_array(pg_temp.mid(22)), 'AC9: the unstamped routine is handed to 22 (21 is all done now)');
select is(pg_temp.snap(3), current_setting('t.before'), 'AC9: changing the assignee gives no bonus (nothing is written)');
select set_config('t.s', pg_temp.sr(21, 3, pg_temp.rid(32), 22)::text, true);
select is(current_setting('t.s')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(22), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'AC9: the next stamp (22''s pair) gives 22''s bonus and the family bonus (21 is all done too)');
select is(pg_temp.balance(3), 5, 'AC9: balance is 2 stamps + 22''s bonus + family 2');

-- 家族 4: 付いた後の編集（担当者の追加・外す・規則・アーカイブ）でボーナスは消えない。大人 31・大人 32
select pg_temp.mkfam(4);
select pg_temp.mkmem(4, 31, true);
select pg_temp.mkmem(4, 32, true);
select pg_temp.mk(4, 41, array[31]);
select pg_temp.sr(31, 4, pg_temp.rid(41), 31);
select is(pg_temp.active_bonuses(4), 'member:31,family', 'setup: both bonuses are active');
select set_config('t.before', pg_temp.snap(4), true);

-- 担当者を足す（32 に未押印の組ができ、家族は全達成でなくなる）
select pg_temp.upd(31, pg_temp.rid(41), array[31, 32], pg_temp.rule('daily', pg_temp.today(4) - 10));
select is(pg_temp.snap(4), current_setting('t.before'), 'AC9: adding an assignee (the family is no longer all done) revokes nothing');
-- 担当者を外す（31 の予定が 0 件になる）
select pg_temp.upd(31, pg_temp.rid(41), array[32], pg_temp.rule('daily', pg_temp.today(4) - 10));
select is(pg_temp.snap(4), current_setting('t.before'), 'AC9: removing the assignee (31 has 0 pairs now) revokes nothing');
-- 規則を今日が予定でないものにする
select pg_temp.upd(31, pg_temp.rid(41), array[32], pg_temp.rule('daily', pg_temp.today(4) - 1, 2));
select is(pg_temp.snap(4), current_setting('t.before'), 'AC9: a rule that is not scheduled today revokes nothing');
-- アーカイブ
select is(pg_temp.arch(32, pg_temp.rid(41)) ->> 'outcome', 'archived', 'AC9: the routine is archived');
select is(pg_temp.snap(4), current_setting('t.before'), 'AC9: archiving revokes nothing (ledger, balance and bonus rows are the same)');
select is(pg_temp.active_bonuses(4), 'member:31,family', 'AC9: both bonuses are still active after all the edits');
select is(pg_temp.balance(4), 4, 'AC9: balance is still 4');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
