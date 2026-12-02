-- E-012-be-3: 今日作ったやることの押印の額（受入条件 15）と、ふつうの使い方で損をしないこと（受入条件 17）
-- 契約は D-207 (d)・D-506・D-507。自分の家族をファイル内で作り（D-201）、day_start_hour は動かさない（今日作ったかどうかは
-- 家族の日付で決まるので、動かすと「昨日までに作った」を作れない）。昨日までに作ったやることは routines.created_at を書き換えて作る。
-- 押印の分は、reason が stamp・unstamp の台帳の行の合計で見る（ボーナスは含めない）
begin;
create extension if not exists pgtap with schema extensions;
select plan(65);

-- 補助（pg_temp。このファイルの中だけ）。id は uid(n)・mid(n)・fid(n)・rid(n) で作る
create function pg_temp.uid(p_n integer) returns uuid language sql as $$ select ('e0128100-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.mid(p_n integer) returns uuid language sql as $$ select ('e0128200-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.fid(p_n integer) returns uuid language sql as $$ select ('e0128300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.rid(p_n integer) returns uuid language sql as $$ select ('e0128400-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

create function pg_temp.mkfam(p_f integer) returns void language sql as $$
  insert into public.families (id, name, timezone, day_start_hour)
  values (pg_temp.fid(p_f), 'e012 today_routine family ' || p_f, 'Asia/Tokyo', 4);
$$;
create function pg_temp.mkmem(p_f integer, p_m integer) returns void language plpgsql as $$
begin
  insert into auth.users (id, email) values (pg_temp.uid(p_m), 'e012-e0128-u' || p_m || '@example.test');
  insert into public.members (id, family_id, user_id, display_name, icon, role, created_at)
  values (pg_temp.mid(p_m), pg_temp.fid(p_f), pg_temp.uid(p_m), 'm' || p_m, 'preset1', 'adult',
          timestamptz '2026-11-01 00:00+09' + p_m * interval '1 minute');
end;
$$;
create function pg_temp.today(p_f integer) returns date language sql as $$
  select private.family_date(pg_temp.fid(p_f), now());
$$;
create function pg_temp.daily(p_f integer) returns jsonb language sql as $$
  select private.rule_json('daily', 1, null, null, null, null, null, pg_temp.today(p_f), null, null);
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

-- やることの名前 → id
create temp table rt (name text primary key, id uuid not null);
create function pg_temp.r(p_name text) returns uuid language sql as $$ select id from pg_temp.rt where name = p_name $$;

-- 今日作ったやること（create_routine）。担当者はメンバー番号の配列
create function pg_temp.cr(p_user integer, p_f integer, p_name text, p_assignees integer[]) returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  v_result := pg_temp.call(p_user, format('select public.create_routine(%L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::uuid[], null)',
    pg_temp.fid(p_f), gen_random_uuid(), 'r', 'sun', pg_temp.daily(p_f),
    (select array_agg(pg_temp.mid(a)) from unnest(p_assignees) a)));
  insert into pg_temp.rt values (p_name, (v_result -> 'routine' ->> 'id')::uuid);
  return v_result;
end;
$$;
create function pg_temp.arc(p_user integer, p_name text) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.archive_routine(%L::uuid)', pg_temp.r(p_name)));
$$;
create function pg_temp.stm(p_user integer, p_f integer, p_name text, p_member integer, p_client uuid default gen_random_uuid())
returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.stamp(%L::uuid, %L::uuid, %L::date, %L::uuid)',
    pg_temp.r(p_name), pg_temp.mid(p_member), pg_temp.today(p_f), p_client));
$$;
create function pg_temp.un(p_user integer, p_stamp uuid) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('select public.unstamp(%L::uuid)', p_stamp));
$$;
-- 昨日までに作ったやること: 作ったあとで created_at を書き換える（postgres）
create function pg_temp.backdate(p_name text, p_created_at timestamptz) returns void language sql as $$
  update public.routines set created_at = p_created_at where id = pg_temp.r(p_name);
$$;
-- 昨日までに作った古いやること（直接 insert）
create function pg_temp.mkold(p_f integer, p_n integer, p_name text, p_assignees integer[]) returns void language plpgsql as $$
begin
  insert into public.routines (id, family_id, title, icon, rule, sort_order, created_at)
  values (pg_temp.rid(p_n), pg_temp.fid(p_f), 'old', 'drop', pg_temp.daily(p_f), 90 + p_n, now() - interval '3 days');
  insert into public.routine_assignees (family_id, routine_id, member_id)
  select pg_temp.fid(p_f), pg_temp.rid(p_n), pg_temp.mid(a) from unnest(p_assignees) a;
  insert into pg_temp.rt values (p_name, pg_temp.rid(p_n));
end;
$$;

-- 条件 0 (f) の方法で残高を使う: 台帳に test_spend の行を足し、同じ額だけ残高を減らす
create function pg_temp.spend(p_f integer, p_amount integer) returns void language plpgsql as $$
begin
  insert into public.energy_ledger (family_id, amount, reason, ref_id) values (pg_temp.fid(p_f), -p_amount, 'test_spend', null);
  update public.family_state set energy_balance = energy_balance - p_amount where family_id = pg_temp.fid(p_f);
end;
$$;

create function pg_temp.balance(p_f integer) returns integer language sql as $$
  select energy_balance from public.family_state where family_id = pg_temp.fid(p_f);
$$;
create function pg_temp.lrows(p_f integer) returns bigint language sql as $$
  select count(*) from public.energy_ledger where family_id = pg_temp.fid(p_f);
$$;
-- 押印の分（reason が stamp・unstamp の台帳の合計）
create function pg_temp.ssum(p_f integer) returns integer language sql as $$
  select coalesce(sum(amount), 0)::integer from public.energy_ledger
  where family_id = pg_temp.fid(p_f) and reason in ('stamp', 'unstamp');
$$;
create function pg_temp.snap(p_f integer) returns text language sql as $$
  select format('ledger=%s balance=%s bonuses=%s active=%s ledger_sum=%s',
    pg_temp.lrows(p_f), pg_temp.balance(p_f),
    (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(p_f)),
    (select count(*) from public.daily_bonuses where family_id = pg_temp.fid(p_f) and canceled_at is null),
    (select coalesce(sum(amount), 0) from public.energy_ledger where family_id = pg_temp.fid(p_f)));
$$;
create function pg_temp.ledger_mismatch() returns bigint language sql as $$
  select count(*) from public.family_state s
  join public.families f on f.id = s.family_id
  where f.name like 'e012 today_routine family %'
    and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0);
$$;

-- 家族 1〜3: 条件 15。家族 4〜11: 条件 17 (ア)〜(キ)。家族 12・13: 条件 15 の押し直し
select pg_temp.mkfam(n) from generate_series(1, 13) n;
select pg_temp.mkmem(1, 1);
select pg_temp.mkmem(2, 2);
select pg_temp.mkmem(3, 3);
select pg_temp.mkmem(4, 4);
select pg_temp.mkmem(4, 5);
select pg_temp.mkmem(5, 6);
select pg_temp.mkmem(6, 7);
select pg_temp.mkmem(7, 8);
select pg_temp.mkmem(8, 9);
select pg_temp.mkmem(9, 10);
select pg_temp.mkmem(10, 11);
select pg_temp.mkmem(11, 12);
select pg_temp.mkmem(12, 13);
select pg_temp.mkmem(13, 14);

-- 条件 15: 数 1 > 数 2 → +1、数 1 = 数 2 → +0、数 1 < 数 2 → +0 --------------------------------------------
-- 家族 1: 大人 1 は今日の予定の組をもう 1 つ（古いやること z。押さない）持ち、+0 の押印が全達成にならないようにする
select pg_temp.mkold(1, 1, 'f1-z', array[1]);
select pg_temp.cr(1, 1, 'f1-a', array[1]);
select pg_temp.cr(1, 1, 'f1-b', array[1]);

select set_config('t.a', pg_temp.stm(1, 1, 'f1-a', 1)::text, true);
select is(current_setting('t.a')::jsonb ->> 'outcome', 'created', 'AC15: number 1 (1) > number 2 (0): created');
select is(current_setting('t.a')::jsonb ->> 'energy_added', '1', 'AC15: number 1 > number 2 is +1');

-- アーカイブは台帳・残高・daily_bonuses を変えない
select set_config('t.before', pg_temp.snap(1), true);
select is(pg_temp.arc(1, 'f1-a') ->> 'outcome', 'archived', 'AC15: the stamped routine is archived');
select is(pg_temp.snap(1), current_setting('t.before'), 'AC15: archiving changes no ledger row, balance or daily_bonuses');

-- 数 1 (1) = 数 2 (1) → +0。それでも created で、押印は残る（台帳に行は書かない）
select set_config('t.lr', pg_temp.lrows(1)::text, true);
select set_config('t.b1', pg_temp.stm(1, 1, 'f1-b', 1)::text, true);
select is(current_setting('t.b1')::jsonb ->> 'outcome', 'created', 'AC15: number 1 (1) = number 2 (1): still created');
select is(current_setting('t.b1')::jsonb ->> 'energy_added', '0', 'AC15: number 1 = number 2 is +0');
select is(
  (select count(*) from public.stamps where id = (current_setting('t.b1')::jsonb -> 'stamp' ->> 'id')::uuid), 1::bigint,
  'AC15: the +0 stamp is kept'
);
select is(pg_temp.ssum(1), 1, 'AC15: the stamp part is still +1 in total');
select is(pg_temp.lrows(1)::text, current_setting('t.lr'), 'AC15: the +0 stamp writes no ledger row');

-- +0 の押印の取消は何も引かず、台帳に行が増えない
select set_config('t.before', pg_temp.snap(1), true);
select set_config('t.u1', pg_temp.un(1, (current_setting('t.b1')::jsonb -> 'stamp' ->> 'id')::uuid)::text, true);
select is(current_setting('t.u1')::jsonb ->> 'outcome', 'canceled', 'AC15: cancelling the +0 stamp is canceled');
select is(current_setting('t.u1')::jsonb ->> 'energy_removed', '0', 'AC15: cancelling a +0 stamp removes nothing');
select is(current_setting('t.u1')::jsonb -> 'revoked_bonuses', '[]'::jsonb, 'AC15: no bonus was involved');
select is(pg_temp.snap(1), current_setting('t.before'), 'AC15: cancelling a +0 stamp adds no ledger row and keeps the balance');

-- その後の押し直しは、初めての押印と同じに決める（残った分が無いので、取消は何も残さない）
select is(pg_temp.stm(1, 1, 'f1-b', 1) ->> 'energy_added', '0', 'AC15: re-stamping right away decides the same as the first stamp (+0)');
select pg_temp.un(1, (select s.id from public.stamps s where s.routine_id = pg_temp.r('f1-b')));
-- 別のやること c を先に押す（数 1 = 1、数 2 = 1 で +0）。そのあと b を押し直すと、数 1 = 2 > 数 2 = 1 で +1
select pg_temp.cr(1, 1, 'f1-c', array[1]);
select is(pg_temp.stm(1, 1, 'f1-c', 1) ->> 'energy_added', '0', 'AC15: another routine is +0 while number 1 = number 2');
select is(pg_temp.stm(1, 1, 'f1-b', 1) ->> 'energy_added', '1',
  'AC15: after the cancel, the re-stamp is decided like a first stamp (number 1 (2) > number 2 (1): +1)');
select is(pg_temp.ssum(1), 2, 'AC15: the stamp part is +2 in total (+1, +0, +0, +1)');
select is(pg_temp.balance(1), 2, 'AC15: the balance is 2 (nobody got a bonus: the old routine is not stamped)');

-- 家族 2: 数 1 (1) < 数 2 (2) → +0。+0 でも全達成に数える
select pg_temp.cr(2, 2, 'f2-p1', array[2]);
select pg_temp.cr(2, 2, 'f2-p2', array[2]);
select pg_temp.cr(2, 2, 'f2-p3', array[2]);
select pg_temp.stm(2, 2, 'f2-p1', 2);
select is(pg_temp.stm(2, 2, 'f2-p2', 2) ->> 'energy_added', '1', 'AC15: two stamps in a row are +1 and +1');
select pg_temp.arc(2, 'f2-p1');
select pg_temp.arc(2, 'f2-p2');
select set_config('t.p3', pg_temp.stm(2, 2, 'f2-p3', 2)::text, true);
select is(current_setting('t.p3')::jsonb ->> 'outcome', 'created', 'AC15: number 1 (1) < number 2 (2): created');
select is(current_setting('t.p3')::jsonb ->> 'energy_added', '0', 'AC15: number 1 < number 2 is +0');
select is(current_setting('t.p3')::jsonb -> 'bonuses',
  jsonb_build_array(
    jsonb_build_object('kind', 'member', 'member_id', pg_temp.mid(2), 'energy_added', 1),
    jsonb_build_object('kind', 'family', 'member_id', null, 'energy_added', 2)),
  'AC15: a +0 stamp counts toward all done (the member and the family bonus are given)');
select is(pg_temp.balance(2), 5, 'AC15: balance is 2 stamps + 0 + 1 + 2');
select set_config('t.before', pg_temp.snap(2), true);
select pg_temp.arc(2, 'f2-p3');
select is(pg_temp.snap(2), current_setting('t.before'), 'AC15: archiving after the bonuses changes no ledger row, balance or daily_bonuses');

-- 家族 3: 昨日までに作ったやることには当てない（今日作ったやることをアーカイブして数 2 が数 1 より大きくても +1）
select pg_temp.cr(3, 3, 'f3-t', array[3]);
select is(pg_temp.stm(3, 3, 'f3-t', 3) ->> 'energy_added', '1', 'AC15: a routine made today is +1 for the first stamp');
select pg_temp.arc(3, 'f3-t');
select pg_temp.mkold(3, 31, 'f3-old', array[3]);
select is(pg_temp.stm(3, 3, 'f3-old', 3) ->> 'energy_added', '1',
  'AC15: a routine made before today is +1 even when number 1 (0) <= number 2 (1)');
select is(pg_temp.ssum(3), 2, 'AC15: the stamp part is +2 in total');

-- 家族 12: 取消で引けた分でも、数 1 が数 2 以下なら押し直しは +0（条件 8・D-128 (4) の「引けた分は再加算」より、この決まりが先）
select pg_temp.cr(13, 12, 'f12-a', array[13]);
select pg_temp.cr(13, 12, 'f12-b', array[13]);
select pg_temp.stm(13, 12, 'f12-a', 13);
select set_config('t.rb', pg_temp.stm(13, 12, 'f12-b', 13)::text, true);
select pg_temp.arc(13, 'f12-a');
select is(pg_temp.un(13, (current_setting('t.rb')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'energy_removed', '1',
  'AC15: the cancel took the +1 of b back (nothing is left over)');
select is(pg_temp.stm(13, 12, 'f12-b', 13) ->> 'energy_added', '0',
  'AC15: the re-stamp is +0 although the +1 was taken back, because number 1 (1) <= number 2 (1)');
select is(pg_temp.ssum(12), 1, 'AC15: the stamp part is +1 in total (a only)');

-- 家族 13: 引けずに残った分がある組は、数 1 > 数 2 でも、その日はずっと +0（D-507 (2)）
select pg_temp.cr(14, 13, 'f13-x', array[14]);
select pg_temp.cr(14, 13, 'f13-y', array[14]);
select set_config('t.sx', pg_temp.stm(14, 13, 'f13-x', 14)::text, true);
select pg_temp.spend(13, 1);
select is(pg_temp.un(14, (current_setting('t.sx')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'energy_removed', '0',
  'AC15: the balance was spent, so the +1 of x could not be taken back');
select is(pg_temp.stm(14, 13, 'f13-y', 14) ->> 'energy_added', '0', 'AC15: y is +0 (number 1 (1) <= number 2 (1, the +1 of x that stayed))');
select set_config('t.sr', (select count(*) from public.energy_ledger where family_id = pg_temp.fid(13) and reason = 'stamp')::text, true);
select is(pg_temp.stm(14, 13, 'f13-x', 14) ->> 'energy_added', '0',
  'AC15: x is +0 for the rest of the day (a +1 stayed) although number 1 (2) > number 2 (1)');
select is((select count(*) from public.energy_ledger where family_id = pg_temp.fid(13) and reason = 'stamp')::text, current_setting('t.sr'),
  'AC15: that stamp writes no stamp ledger row');
select is(pg_temp.ssum(13), 1, 'AC15: the stamp part stays +1 in total');

-- 条件 17 --------------------------------------------------------------------
-- (ア) 今日 6 件作って 6 件押すと +6。担当者が 2 人のやることを 2 人とも押すと +2
select pg_temp.cr(4, 4, 'f4-r' || n, array[4]) from generate_series(1, 6) n;
select pg_temp.stm(4, 4, 'f4-r' || n, 4) from generate_series(1, 6) n;
select is(pg_temp.ssum(4), 6, 'AC17 (a): 6 routines made today and 6 stamps are +6');
select pg_temp.cr(4, 4, 'f4-x', array[4, 5]);
select is(pg_temp.stm(4, 4, 'f4-x', 4) ->> 'energy_added', '1', 'AC17 (a): a routine for two people: the first person is +1');
select is(pg_temp.stm(4, 4, 'f4-x', 5) ->> 'energy_added', '1', 'AC17 (a): a routine for two people: the second person is +1');
select is(pg_temp.ssum(4), 8, 'AC17 (a): the stamp part is +8 in total');

-- (イ) 間違えて作り、押さずにアーカイブし、正しいものを作って押すと +1
select pg_temp.cr(6, 5, 'f5-wrong', array[6]);
select pg_temp.arc(6, 'f5-wrong');
select pg_temp.cr(6, 5, 'f5-right', array[6]);
select is(pg_temp.stm(6, 5, 'f5-right', 6) ->> 'energy_added', '1', 'AC17 (b): a routine made by mistake and archived unstamped does not cost: +1');
select is(pg_temp.ssum(5), 1, 'AC17 (b): the stamp part is +1 in total');
-- 押してからアーカイブしても、アーカイブでは減らず、合計 +1
select pg_temp.cr(7, 6, 'f6-wrong', array[7]);
select pg_temp.stm(7, 6, 'f6-wrong', 7);
select pg_temp.arc(7, 'f6-wrong');
select is(pg_temp.ssum(6), 1, 'AC17 (b): archiving a stamped routine does not take the +1 back');
select pg_temp.cr(7, 6, 'f6-right', array[7]);
select pg_temp.stm(7, 6, 'f6-right', 7);
select is(pg_temp.ssum(6), 1, 'AC17 (b): the stamp part is +1 in total (the second routine is +0)');

-- (ウ) 今日作ったものを押して取り消し、押し直すと、合計 +1
select pg_temp.cr(8, 7, 'f7-x', array[8]);
select set_config('t.x', pg_temp.stm(8, 7, 'f7-x', 8)::text, true);
select is(pg_temp.un(8, (current_setting('t.x')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'energy_removed', '1', 'AC17 (c): the cancel takes the +1 back');
select is(pg_temp.ssum(7), 0, 'AC17 (c): the stamp part is 0 after the cancel');
select is(pg_temp.stm(8, 7, 'f7-x', 8) ->> 'energy_added', '1', 'AC17 (c): the re-stamp is +1 again');
select is(pg_temp.ssum(7), 1, 'AC17 (c): the stamp part is +1 in total');

-- (エ) 昨日までに作ったやることは、今日のアーカイブに関係なく +1
select pg_temp.cr(9, 8, 'f8-t1', array[9]);
select pg_temp.stm(9, 8, 'f8-t1', 9);
select pg_temp.arc(9, 'f8-t1');
select pg_temp.cr(9, 8, 'f8-o1', array[9]);
select pg_temp.backdate('f8-o1', now() - interval '1 day');
select is(pg_temp.stm(9, 8, 'f8-o1', 9) ->> 'energy_added', '1', 'AC17 (d): a routine made yesterday is +1 after a stamped routine of today was archived');
select pg_temp.cr(9, 8, 'f8-t2', array[9]);
select is(pg_temp.stm(9, 8, 'f8-t2', 9) ->> 'energy_added', '0', 'AC17 (d): (a routine of today is +0 here: number 1 = number 2)');
select pg_temp.cr(9, 8, 'f8-o2', array[9]);
select pg_temp.backdate('f8-o2', now() - interval '2 days');
select is(pg_temp.stm(9, 8, 'f8-o2', 9) ->> 'energy_added', '1', 'AC17 (d): a routine made two days ago is +1 whatever the numbers are');
select is(pg_temp.ssum(8), 3, 'AC17 (d): the stamp part is +3 in total');

-- (オ) 1 件目を押してアーカイブし、2 件目が +0 になっても、2 件目を消さずに 3 件目を押すと +1
select pg_temp.cr(10, 9, 'f9-r1', array[10]);
select pg_temp.cr(10, 9, 'f9-r2', array[10]);
select pg_temp.cr(10, 9, 'f9-r3', array[10]);
select is(pg_temp.stm(10, 9, 'f9-r1', 10) ->> 'energy_added', '1', 'AC17 (e): the first stamp is +1');
select pg_temp.arc(10, 'f9-r1');
select is(pg_temp.stm(10, 9, 'f9-r2', 10) ->> 'energy_added', '0', 'AC17 (e): the second stamp is +0');
select is(pg_temp.stm(10, 9, 'f9-r3', 10) ->> 'energy_added', '1', 'AC17 (e): the third stamp is +1 without cancelling the second');
select is(pg_temp.ssum(9), 2, 'AC17 (e): the stamp part is +2 in total');
select is((select count(*) from public.stamps where routine_id = pg_temp.r('f9-r2')), 1::bigint, 'AC17 (e): the +0 stamp is still there');

-- (カ) 夜 23 時に作り、次の日（午前 4 時の後）に押すと +1
select pg_temp.cr(11, 10, 'f10-t', array[11]);
select pg_temp.stm(11, 10, 'f10-t', 11);
select pg_temp.arc(11, 'f10-t');
select pg_temp.cr(11, 10, 'f10-night', array[11]);
select pg_temp.backdate('f10-night', ((pg_temp.today(10) - 1) + time '23:00') at time zone 'Asia/Tokyo');
select is(private.family_date(pg_temp.fid(10), (select created_at from public.routines where id = pg_temp.r('f10-night'))),
  pg_temp.today(10) - 1, 'AC17 (f): the routine counts as made on the previous day of the family');
select is(pg_temp.stm(11, 10, 'f10-night', 11) ->> 'energy_added', '1', 'AC17 (f): stamping it the next day is +1');
select is(pg_temp.ssum(10), 2, 'AC17 (f): the stamp part is +2 in total');

-- (キ) (オ) の 2 件目が +0 の時点で、1 件目の押印を取り消し、2 件目を取り消して押し直すと +1
select pg_temp.cr(12, 11, 'f11-r1', array[12]);
select pg_temp.cr(12, 11, 'f11-r2', array[12]);
select set_config('t.k1', pg_temp.stm(12, 11, 'f11-r1', 12)::text, true);
select pg_temp.arc(12, 'f11-r1');
select set_config('t.k2', pg_temp.stm(12, 11, 'f11-r2', 12)::text, true);
select is(current_setting('t.k2')::jsonb ->> 'energy_added', '0', 'AC17 (g): the second stamp is +0 at this point');
select is(pg_temp.un(12, (current_setting('t.k1')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'energy_removed', '1',
  'AC17 (g): cancelling the first (archived) stamp takes the +1 back');
select is(pg_temp.un(12, (current_setting('t.k2')::jsonb -> 'stamp' ->> 'id')::uuid) ->> 'energy_removed', '0',
  'AC17 (g): cancelling the +0 stamp removes nothing');
select is(pg_temp.stm(12, 11, 'f11-r2', 12) ->> 'energy_added', '1', 'AC17 (g): the re-stamp of the second routine is +1');
select is(pg_temp.ssum(11), 1, 'AC17 (g): the stamp part is +1 in total');

-- 台帳の合計 = 残高 ------------------------------------------------------------
select is(pg_temp.ledger_mismatch(), 0::bigint, 'invariant: the ledger sum equals energy_balance for each family');

select * from finish();
rollback;
