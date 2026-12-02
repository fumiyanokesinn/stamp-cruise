-- E-012-be-2: 取消のテスト（受入条件 5・6・7。D-207 (a)・(b)・(d)）
-- 自分の家族をファイル内で作る（D-201）。日が変わった後は、家族のタイムゾーンを +14 時間から -12 時間に変えて作る（壁時計を待たない）。
-- 押す・取り消す・押し直すだけの流れは E-012_unstamp_basic.sql にあるので、ここは重ねない
begin;
create extension if not exists pgtap with schema extensions;
select plan(76);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0129100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0129200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0129300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e0129400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 家族 f（切り替え時刻・タイムゾーンは引数）と、メンバー m（大人なら同じ番号のユーザーでログインできる。子どもは null）
create function pg_temp.mkfam(p_f integer, p_day_start integer default 4, p_tz text default 'Asia/Tokyo') returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 e0129 family ' || p_f, p_tz, p_day_start);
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
  where f.name like 'e012 e0129 family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;
-- 「エネルギーを使った状態」を作る（D-207 (f)。台帳に test_spend を足し、残高を同じだけ減らす）
create function pg_temp.spend(p_f integer, p_amount integer) returns void language plpgsql as $$
begin
  insert into public.energy_ledger (family_id, amount, reason, ref_id) values (pg_temp.fid(p_f), -p_amount, 'test_spend', null);
  update public.family_state set energy_balance = energy_balance - p_amount where family_id = pg_temp.fid(p_f);
end;
$$;

-- 家族 1: 大人 1・大人 2（ログインする）・こども 3。やることは r1（大人 1）・r2（大人 2）・r3（こども 3）
select pg_temp.mkfam(1);
select pg_temp.mkmem(1, 1, true);
select pg_temp.mkmem(1, 2, true);
select pg_temp.mkmem(1, 3, false);
select pg_temp.mk(1, 1, array[1]);
select pg_temp.mk(1, 2, array[2]);
select pg_temp.mk(1, 3, array[3]);

select set_config('t.s1', pg_temp.st(1, 1, 1, 1)::text, true);
select set_config('t.s2', pg_temp.st(1, 1, 2, 2)::text, true);
select set_config('t.s3', pg_temp.st(1, 1, 3, 3)::text, true);
select is(pg_temp.balance(1), 8, 'setup: 3 stamps + 3 member bonuses + family bonus (2) = 8');
select is(pg_temp.active_bonuses(1), 'member:1,member:2,member:3,family', 'setup: three member bonuses and the family bonus are active');

-- 条件 5: 子どもの分を大人が取り消す。個人も家族も崩れる ---------------------------
select set_config('t.u3', pg_temp.un(1, (current_setting('t.s3')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u3')::jsonb ->> 'outcome', 'canceled', 'AC5: an adult cancels the child''s stamp');
select is(current_setting('t.u3')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(3), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'AC5: the child''s member bonus and the family bonus are revoked');
select is((current_setting('t.u3')::jsonb ->> 'energy_balance')::int, 4, 'AC5: balance is 8 - 1 - 1 - 2 = 4');
select is(pg_temp.active_bonuses(1), 'member:1,member:2', 'AC5: the other members'' bonuses stay active');
select is(pg_temp.ledger_sum(1), 4, 'AC5: the ledger sum follows the balance');

-- 押し直すと付け直る → 別の大人が、また別の大人の分を取り消す（個人も家族も崩れる）
select set_config('t.s3b', pg_temp.st(1, 1, 3, 3)::text, true);
select is(pg_temp.balance(1), 8, 'AC5: restamping the child''s pair gives the bonuses again (balance 8)');
select set_config('t.u1', pg_temp.un(2, (current_setting('t.s1')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u1')::jsonb ->> 'outcome', 'canceled', 'AC5: another adult cancels an adult''s stamp');
select is(current_setting('t.u1')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(1), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'AC5: the member bonus and the family bonus are revoked');
select is(pg_temp.active_bonuses(1), 'member:2,member:3', 'AC5: only the others'' member bonuses remain (they do not change)');
select is(pg_temp.balance(1), 4, 'AC5: balance is 8 - 4 = 4');
select is(pg_temp.ledger_sum(1), 4, 'AC5: the ledger sum follows the balance');

-- 家族 2: 個人だけ崩れる（家族のボーナスはまだ付いていない）。大人 11・大人 12・こども 13
select pg_temp.mkfam(2);
select pg_temp.mkmem(2, 11, true);
select pg_temp.mkmem(2, 12, true);
select pg_temp.mkmem(2, 13, false);
select pg_temp.mk(2, 21, array[11]);
select pg_temp.mk(2, 22, array[12]);
select pg_temp.mk(2, 23, array[13]);
select set_config('t.f2a', pg_temp.st(11, 2, 21, 11)::text, true);
select pg_temp.st(11, 2, 22, 12);
select is(pg_temp.active_bonuses(2), 'member:11,member:12', 'AC5: two member bonuses, no family bonus (the child has not stamped)');
select is(pg_temp.balance(2), 4, 'AC5: balance is 2 stamps + 2 member bonuses');
select set_config('t.u', pg_temp.un(12, (current_setting('t.f2a')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(11), 'energy_removed', 1)),
  'AC5: only the member bonus is revoked (the family bonus was never given)');
select is(current_setting('t.u')::jsonb ->> 'energy_removed', '1', 'AC5: the stamp part is removed (1)');
select is(pg_temp.active_bonuses(2), 'member:12', 'AC5: the other member''s bonus does not change');
select is(pg_temp.balance(2), 2, 'AC5: balance is 4 - 1 - 1 = 2');
select is(pg_temp.ledger_sum(2), 2, 'AC5: the ledger sum follows the balance');

-- 家族 3: 崩れない。大人 21 は 2 件の予定、大人 22 は 1 件 + いつでも 1 件
select pg_temp.mkfam(3);
select pg_temp.mkmem(3, 21, true);
select pg_temp.mkmem(3, 22, true);
select pg_temp.mk(3, 31, array[21]);
select pg_temp.mk(3, 32, array[21]);
select pg_temp.mk(3, 33, array[22]);
select pg_temp.mk(3, 34, array[22], pg_temp.rule('anytime', pg_temp.today(3) - 10));
select set_config('t.f3a', pg_temp.st(21, 3, 31, 21)::text, true);
select pg_temp.st(21, 3, 33, 22);
select set_config('t.f3any', pg_temp.st(21, 3, 34, 22)::text, true);
select is(pg_temp.active_bonuses(3), 'member:22', 'AC5: only the member with every pair stamped has a bonus (the anytime stamp does not count)');
select is(pg_temp.balance(3), 4, 'AC5: balance is 3 stamps + 1 member bonus');

-- 全達成でない人の押印を取り消しても、ほかの人のボーナスは変わらない
select set_config('t.u', pg_temp.un(22, (current_setting('t.f3a')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'AC5: canceling a stamp of someone who was not all done revokes no bonus');
select is(current_setting('t.u')::jsonb ->> 'energy_removed', '1', 'AC5: the stamp part is still removed (1)');
select is(pg_temp.active_bonuses(3), 'member:22', 'AC5: the other member''s bonus does not change');
select is(pg_temp.balance(3), 3, 'AC5: balance only drops by the stamp (-1)');

-- いつでも（anytime）の押印の取消は、全達成の人のボーナスに影響しない
select set_config('t.u', pg_temp.un(21, (current_setting('t.f3any')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'AC5: canceling an anytime stamp revokes no bonus');
select is(pg_temp.active_bonuses(3), 'member:22', 'AC5: the all-done member keeps the bonus after the anytime stamp is canceled');
select is(pg_temp.balance(3), 2, 'AC5: balance is 3 - 1 = 2 (the anytime stamp was +1)');
select is(pg_temp.ledger_sum(3), 2, 'AC5: the ledger sum follows the balance');

-- 家族 4: アーカイブ済み・担当者から外れた組の取消。大人 31・大人 32
select pg_temp.mkfam(4);
select pg_temp.mkmem(4, 31, true);
select pg_temp.mkmem(4, 32, true);
select pg_temp.mk(4, 41, array[31]);
select pg_temp.mk(4, 42, array[32]);
select pg_temp.mk(4, 43, array[32]);
select pg_temp.st(31, 4, 41, 31);
select set_config('t.f4b', pg_temp.st(31, 4, 42, 32)::text, true);
select set_config('t.f4c', pg_temp.st(31, 4, 43, 32)::text, true);
select is(pg_temp.active_bonuses(4), 'member:31,member:32,family', 'setup: both members and the family are all done');
select is(pg_temp.balance(4), 7, 'setup: 3 stamps + 2 member bonuses + family bonus (2) = 7');

-- アーカイブした組の取消。残りの組は押印済みなので全達成のまま
update public.routines set archived_at = now() where id = pg_temp.rid(43);
select set_config('t.u', pg_temp.un(31, (current_setting('t.f4c')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC5: a stamp of an archived routine can be canceled');
select is(current_setting('t.u')::jsonb ->> 'energy_removed', '1', 'AC5: the archived pair''s stamp part is removed (1)');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'AC5: the archived pair is out of the count, so the remaining pairs are still all done');
select is(pg_temp.balance(4), 6, 'AC5: balance is 7 - 1 = 6');

-- 担当者から外れた組の取消。その人の予定が 0 件になるので個人のボーナスが取り消される。もう一人は全達成のままなので家族は残る
delete from public.routine_assignees where routine_id = pg_temp.rid(42) and member_id = pg_temp.mid(32);
select set_config('t.u', pg_temp.un(32, (current_setting('t.f4b')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb ->> 'outcome', 'canceled', 'AC5: a stamp of a pair that is no longer assigned can be canceled');
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(32), 'energy_removed', 1)),
  'AC5: the member who now has 0 scheduled pairs loses the member bonus; the family bonus stays (the rest are all done)');
select is(pg_temp.active_bonuses(4), 'member:31,family', 'AC5: the family bonus and the other member bonus remain');
select is(pg_temp.balance(4), 4, 'AC5: balance is 6 - 1 - 1 = 4');
select is(pg_temp.ledger_sum(4), 4, 'AC5: the ledger sum follows the balance');

-- 家族 5: 取消の後に予定が 0 件になる（アーカイブ）。ただ一人の人なので、家族のボーナスも取り消される
select pg_temp.mkfam(5);
select pg_temp.mkmem(5, 41, true);
select pg_temp.mk(5, 51, array[41]);
select set_config('t.f5', pg_temp.st(41, 5, 51, 41)::text, true);
select is(pg_temp.balance(5), 4, 'setup: stamp 1 + member bonus 1 + family bonus 2');
update public.routines set archived_at = now() where id = pg_temp.rid(51);
select set_config('t.u', pg_temp.un(41, (current_setting('t.f5')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u')::jsonb -> 'revoked_bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(41), 'energy_removed', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_removed', 2)),
  'AC5: nobody has a scheduled pair after the cancel, so both bonuses are revoked');
select is(pg_temp.active_bonuses(5), '-', 'AC5: no active bonus is left');
select is(pg_temp.balance(5), 0, 'AC5: balance is back to 0');
select is(pg_temp.ledger_sum(5), 0, 'AC5: the ledger sum follows the balance');

-- 家族 6: 日が変わった後（タイムゾーンを +14 時間から -12 時間に変えて、今日を必ずずらす。壁時計は待たない）
-- 大人 51（ログインする）・こども 52。r1 は 51 と 52、r2 は 51
select pg_temp.mkfam(6, 4, 'Pacific/Kiritimati');
select pg_temp.mkmem(6, 51, true);
select pg_temp.mkmem(6, 52, false);
select pg_temp.mk(6, 61, array[51, 52]);
select pg_temp.mk(6, 62, array[51]);
select set_config('t.day', pg_temp.today(6)::text, true);
select set_config('t.f6a', pg_temp.st(51, 6, 61, 51)::text, true);   -- (r1, 51)
select set_config('t.f6b', pg_temp.st(51, 6, 61, 52)::text, true);   -- (r1, 52): 52 は予定が 1 件だけなので個人のボーナス
select is(pg_temp.balance(6), 3, 'setup: 2 stamps + the child''s member bonus');

-- 条件 7: 取り消した client_id を別の組・別の日で送ると SC003（今日のうち）
select set_config('t.u6a', pg_temp.un(51, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u6a')::jsonb ->> 'outcome', 'canceled', 'setup: the first stamp is canceled');
select is(current_setting('t.u6a')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'setup: nothing else is revoked (51 still had r2)');
select set_config('t.before', pg_temp.snap(6), true);
select is(pg_temp.st_err(51, 6, 62, 51, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'client_id')::uuid),
  'SC003 client_id_conflict', 'AC7: the canceled client_id on another routine is SC003');
select is(pg_temp.st_err(51, 6, 61, 52, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'client_id')::uuid),
  'SC003 client_id_conflict', 'AC7: the canceled client_id for another member is SC003');
select is(pg_temp.st_err(51, 6, 61, 51, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'client_id')::uuid, 1),
  'SC003 client_id_conflict', 'AC7: the canceled client_id on another day is SC003');
select is(pg_temp.snap(6), current_setting('t.before'), 'AC7: the SC003 rejections write nothing');

-- 日が変わる。取消済みの再送は replayed、取り消した client_id の stamp は canceled（元の日で送る）、別の日は SC003
update public.families set timezone = 'Etc/GMT+12' where id = pg_temp.fid(6);
select isnt(pg_temp.today(6)::text, current_setting('t.day'), 'setup: the family''s day has changed');
select set_config('t.before', pg_temp.snap(6), true);

select is(pg_temp.un_err(51, (current_setting('t.f6b')::jsonb -> 'stamp' ->> 'id')::uuid), 'SC001 not_today',
  'AC6: canceling a stamp of an earlier day is SC001');
select is(pg_temp.snap(6), current_setting('t.before'), 'AC6: the SC001 rejection writes nothing');
select is(pg_temp.active_bonuses(6), 'member:52', 'AC6: the child''s bonus is untouched by the rejected cancel');

select set_config('t.r', pg_temp.un(51, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.r')::jsonb ->> 'outcome', 'replayed', 'AC7: resending a cancel after the day changed is replayed');
select is(current_setting('t.r')::jsonb - 'outcome', current_setting('t.u6a')::jsonb - 'outcome',
  'AC7: the replay returns the same values as the first cancel');
select is(pg_temp.snap(6), current_setting('t.before'), 'AC7: the replay writes nothing');

select set_config('t.c', pg_temp.call(51, format('select public.stamp(%L, %L, %L, %L)', pg_temp.rid(61), pg_temp.mid(51),
  current_setting('t.day')::date, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'client_id')::uuid))::text, true);
select is(current_setting('t.c')::jsonb ->> 'outcome', 'canceled', 'AC7: the canceled client_id on the same pair and day is canceled, even after the day changed');
select is(current_setting('t.c')::jsonb ->> 'energy_added', '0', 'AC7: canceled adds no energy');
select is(current_setting('t.c')::jsonb -> 'bonuses', '[]'::jsonb, 'AC7: canceled has no bonuses');
select is(current_setting('t.c')::jsonb -> 'stamp' ->> 'id', current_setting('t.f6a')::jsonb -> 'stamp' ->> 'id', 'AC7: canceled returns the canceled stamp');
select is(pg_temp.snap(6), current_setting('t.before'), 'AC7: canceled writes nothing');
select is(pg_temp.st_err(51, 6, 61, 51, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'client_id')::uuid),
  'SC003 client_id_conflict', 'AC7: the same client_id with the new day''s date is SC003');
select is(pg_temp.snap(6), current_setting('t.before'), 'AC7: the SC003 rejection writes nothing');

-- 条件 6: そのほかの拒否（今日の家族 1 の押印で）
select set_config('t.before1', pg_temp.snap(1), true);
select set_config('t.before6', pg_temp.snap(6), true);
select is(pg_temp.un_err(21, (current_setting('t.s2')::jsonb -> 'stamp' ->> 'id')::uuid), '42501 not_family_member',
  'AC6: a user of another family cannot cancel (not_family_member)');
select is(pg_temp.un_err(1, gen_random_uuid()), '42501 not_family_member', 'AC6: a stamp that does not exist is not_family_member');
select is(pg_temp.err(1, 'select public.unstamp(null)'), '22023 invalid_argument', 'AC6: null is invalid_argument');
select is(pg_temp.un_err(21, (current_setting('t.f6a')::jsonb -> 'stamp' ->> 'id')::uuid), '42501 not_family_member',
  'AC6: another family cannot see (or replay) a canceled stamp either');
select is(pg_temp.snap(1), current_setting('t.before1'), 'AC6: the rejections write nothing (family 1)');
select is(pg_temp.snap(6), current_setting('t.before6'), 'AC6: the rejections write nothing (family 6)');
select is(substring(pg_temp.err_anon(format('select public.unstamp(%L)', (current_setting('t.s2')::jsonb -> 'stamp' ->> 'id')::uuid)), '^42501 permission denied'),
  '42501 permission denied', 'AC6: anon cannot execute unstamp (permission denied)');
select is(pg_temp.snap(1), current_setting('t.before1'), 'AC6: the anon call writes nothing');

select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
