-- E-012-be-1: 予定に無い組の押印の拒否と、押せる組（受入条件 1 の (ア)〜(キ)。D-158・D-207 (b)）
-- 自分の家族をファイル内で作る（D-201）。予定の計算は E-011 の private.is_scheduled。ここは stamp が使うかどうか
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

-- 準備 -----------------------------------------------------------------------
insert into auth.users (id, email) values
  ('e0125000-0000-4000-8000-0000000000a1', 'e012-schedule-a1@example.test');

insert into public.families (id, name, timezone, day_start_hour) values
  ('e0125100-0000-4000-8000-00000000000a', 'e012 schedule', 'Asia/Tokyo', 4);

-- m_a = ログインする大人、m_c = 子ども
insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0125200-0000-4000-8000-0000000000a1', 'e0125100-0000-4000-8000-00000000000a',
   'e0125000-0000-4000-8000-0000000000a1', 'adult', 'preset1', 'adult'),
  ('e0125200-0000-4000-8000-0000000000c1', 'e0125100-0000-4000-8000-00000000000a', null, 'child', 'preset3', 'child');

-- 呼び出しの補助（ロールを authenticated に切り替えて実行し、戻す）
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$
declare
  v_result jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  set local role authenticated;
  execute p_sql into v_result;
  reset role;
  return v_result;
end;
$$;

-- SQL を実行して「SQLSTATE message detail」を返す
create function pg_temp.err(p_user uuid, p_sql text) returns text language plpgsql as $$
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

create function pg_temp.today() returns date language sql as $$
  select private.family_date('e0125100-0000-4000-8000-00000000000a', now());
$$;

-- 組を押す SQL（日付は家族の今日）
create function pg_temp.stamp_sql(p_routine uuid, p_member uuid, p_client uuid default gen_random_uuid()) returns text
language sql as $$
  select format('select public.stamp(%L, %L, %L, %L)', p_routine, p_member, pg_temp.today(), p_client);
$$;

create function pg_temp.rid(p_n integer) returns uuid language sql as $$
  select ('e0125300-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid;
$$;

-- やることを作る。3 日前に作ったことにする（今日作ったやることの額の決まりを避ける）。担当は既定で大人だけ
create function pg_temp.mk(
  p_n integer, p_rule jsonb, p_assignee uuid default 'e0125200-0000-4000-8000-0000000000a1',
  p_archived boolean default false, p_time text default null,
  p_frequency text default 'daily', p_weekdays smallint[] default null
) returns void language sql as $$
  with r as (
    insert into public.routines (id, family_id, title, icon, rule, sort_order, created_at, archived_at, time_of_day,
                                 frequency, weekdays)
    values (pg_temp.rid(p_n), 'e0125100-0000-4000-8000-00000000000a', 'r' || p_n, 'drop', p_rule, p_n,
            now() - interval '3 days', case when p_archived then now() end, p_time, p_frequency, p_weekdays)
    returning id, family_id
  )
  insert into public.routine_assignees (family_id, routine_id, member_id)
  select family_id, id, p_assignee from r;
$$;

create function pg_temp.snap() returns text language sql as $$
  select format('stamps=%s ledger=%s balance=%s bonuses=%s cancellations=%s',
    (select count(*) from public.stamps where family_id = 'e0125100-0000-4000-8000-00000000000a'),
    (select count(*) from public.energy_ledger where family_id = 'e0125100-0000-4000-8000-00000000000a'),
    (select energy_balance from public.family_state where family_id = 'e0125100-0000-4000-8000-00000000000a'),
    (select count(*) from public.daily_bonuses where family_id = 'e0125100-0000-4000-8000-00000000000a'),
    (select count(*) from private.stamp_cancellations where family_id = 'e0125100-0000-4000-8000-00000000000a'));
$$;

create function pg_temp.rule(p_freq text, p_start date, p_interval integer default 1, p_weekdays integer[] default null,
  p_month_day integer default null, p_month integer default null, p_until date default null, p_count integer default null)
returns jsonb language sql as $$
  select private.rule_json(p_freq, p_interval, p_weekdays, p_month_day, null, null, p_month, p_start, p_until, p_count);
$$;

-- 今日の曜日・日・月と違う値
select set_config('t.today', pg_temp.today()::text, true);
select set_config('t.other_dow', ((extract(isodow from pg_temp.today())::integer % 7) + 1)::text, true);
select set_config('t.other_day', ((extract(day from pg_temp.today())::integer % 28) + 1)::text, true);
select set_config('t.other_month', ((extract(month from pg_temp.today())::integer % 12) + 1)::text, true);

-- (ア) 今日が予定でない繰り返し（SC002 not_scheduled。何も書かない）------------------
select pg_temp.mk(1, pg_temp.rule('daily', pg_temp.today() - 1, 2));
select pg_temp.mk(2, pg_temp.rule('weekly', pg_temp.today() - 14, 1, array[current_setting('t.other_dow')::integer]));
select pg_temp.mk(3, pg_temp.rule('monthly', pg_temp.today() - 60, 1, null, current_setting('t.other_day')::integer));
select pg_temp.mk(4, pg_temp.rule('yearly', pg_temp.today() - 400, 1, null, 1, current_setting('t.other_month')::integer));
select pg_temp.mk(5, pg_temp.rule('daily', pg_temp.today() + 1));
select pg_temp.mk(6, pg_temp.rule('daily', pg_temp.today() - 10, 1, null, null, null, pg_temp.today() - 1));
select pg_temp.mk(7, pg_temp.rule('daily', pg_temp.today() - 3, 1, null, null, null, null, 2));
-- (イ) 繰り返さない: 開始日が今日でない
select pg_temp.mk(8, pg_temp.rule('once', pg_temp.today() - 1));
select pg_temp.mk(9, pg_temp.rule('once', pg_temp.today() + 1));
-- (ウ) いつでも: 開始日より前
select pg_temp.mk(10, pg_temp.rule('anytime', pg_temp.today() + 1));
-- 古い列が「今日」でも、規則が今日でなければ押せない
select pg_temp.mk(11, pg_temp.rule('weekly', pg_temp.today() - 14, 1, array[current_setting('t.other_dow')::integer]),
  'e0125200-0000-4000-8000-0000000000a1', false, null, 'weekly', array[extract(isodow from pg_temp.today())::smallint]);

-- 第 N 曜日・最終曜日（今日の曜日と違う曜日）
select pg_temp.mk(12, private.rule_json('monthly', 1, null, null, 2, current_setting('t.other_dow')::integer, null,
  pg_temp.today() - 60, null, null));
select pg_temp.mk(13, private.rule_json('monthly', 1, null, null, -1, current_setting('t.other_dow')::integer, null,
  pg_temp.today() - 60, null, null));

select is(
  (select count(*) from public.routines r
   where r.family_id = 'e0125100-0000-4000-8000-00000000000a' and private.is_scheduled(r.rule, pg_temp.today())),
  0::bigint, '(ア)〜(ウ): precondition: none of the 13 routines is scheduled today'
);

select set_config('t.before', pg_temp.snap(), true);

select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(1), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): daily with an interval of 2 on an off day is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(2), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): weekly on another weekday is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(3), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): monthly on another day is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(4), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): yearly in another month is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(5), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): daily that starts tomorrow is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(6), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): daily that ended yesterday is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(7), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): daily whose count is used up is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(8), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(イ): once that started yesterday is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(9), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(イ): once that starts tomorrow is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(10), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ウ): anytime before its start date is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(11), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', 'legacy weekdays that match today do not make an unscheduled rule stampable');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(12), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): the 2nd weekday of the month on another weekday is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(13), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_scheduled', '(ア): the last weekday of the month on another weekday is rejected');
select is(pg_temp.snap(), current_setting('t.before'), '(ア)〜(ウ): rejected stamps write nothing');

-- (エ)(オ) 担当者でない・アーカイブ済み。detail の順は member_not_in_family → routine_archived → not_assignee → not_scheduled
select pg_temp.mk(21, pg_temp.rule('daily', pg_temp.today() - 5), 'e0125200-0000-4000-8000-0000000000c1');
select pg_temp.mk(22, pg_temp.rule('daily', pg_temp.today() - 5), 'e0125200-0000-4000-8000-0000000000a1', true);
-- アーカイブ済みで予定でもない → archived が先
select pg_temp.mk(23, pg_temp.rule('daily', pg_temp.today() - 1, 2), 'e0125200-0000-4000-8000-0000000000a1', true);
-- 担当者でなく予定でもない → not_assignee が先
select pg_temp.mk(24, pg_temp.rule('daily', pg_temp.today() - 1, 2), 'e0125200-0000-4000-8000-0000000000c1');
select set_config('t.before', pg_temp.snap(), true);

select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(21), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_assignee', '(エ): not the assignee is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(22), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable routine_archived', '(オ): archived is rejected');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(23), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable routine_archived', 'archived wins over not scheduled');
select is(pg_temp.err('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(24), 'e0125200-0000-4000-8000-0000000000a1')),
  'SC002 not_assignable not_assignee', 'not assignee wins over not scheduled');
select is(pg_temp.snap(), current_setting('t.before'), '(エ)(オ): rejected stamps write nothing');

-- (カ)(キ) 押せる組。古い列 frequency・weekdays と time_of_day は判定に関係しない -------------
select pg_temp.mk(31, pg_temp.rule('daily', pg_temp.today() - 5));
select pg_temp.mk(32, pg_temp.rule('once', pg_temp.today()));
select pg_temp.mk(33, pg_temp.rule('daily', pg_temp.today() - 2, 2));
select pg_temp.mk(34, pg_temp.rule('weekly', pg_temp.today() - 14, 1, array[extract(isodow from pg_temp.today())::integer]));
select pg_temp.mk(35, pg_temp.rule('monthly', pg_temp.today() - 60, 1, null, extract(day from pg_temp.today())::integer));
select pg_temp.mk(36, pg_temp.rule('anytime', pg_temp.today()));
select pg_temp.mk(37, pg_temp.rule('anytime', pg_temp.today() - 30));
-- 古い列が別の日を指していても、規則が今日なら押せる
select pg_temp.mk(38, pg_temp.rule('daily', pg_temp.today() - 5), 'e0125200-0000-4000-8000-0000000000a1', false, null,
  'weekly', array[current_setting('t.other_dow')::smallint]);
-- 時間帯は押せるかどうかに関係しない
select pg_temp.mk(39, pg_temp.rule('daily', pg_temp.today() - 5), 'e0125200-0000-4000-8000-0000000000a1', false, '00:00');
select pg_temp.mk(40, pg_temp.rule('daily', pg_temp.today() - 5), 'e0125200-0000-4000-8000-0000000000a1', false, '23:59');

select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(31), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(カ): daily today is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(32), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(カ): once that starts today is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(33), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(カ): daily with an interval of 2 on an on day is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(34), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(カ): weekly on today''s weekday is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(35), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(カ): monthly on today''s day is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(36), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(キ): anytime that starts today is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(37), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', '(キ): anytime that started long ago is stampable');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(37), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'duplicate', '(キ): anytime is once a day (the second is duplicate)');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(38), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', 'legacy weekdays on another day do not block a scheduled rule');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(39), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', 'time_of_day 00:00 does not matter');
select is(pg_temp.call('e0125000-0000-4000-8000-0000000000a1', pg_temp.stamp_sql(pg_temp.rid(40), 'e0125200-0000-4000-8000-0000000000a1')) ->> 'outcome',
  'created', 'time_of_day 23:59 does not matter');

-- 台帳の合計と残高の一致（D-201 (4)）
select is(
  (select count(*) from public.family_state s
   where s.family_id = 'e0125100-0000-4000-8000-00000000000a'
     and s.energy_balance <> coalesce((select sum(l.amount) from public.energy_ledger l where l.family_id = s.family_id), 0)),
  0::bigint, 'invariant: the ledger sum equals energy_balance'
);

select * from finish();
rollback;
