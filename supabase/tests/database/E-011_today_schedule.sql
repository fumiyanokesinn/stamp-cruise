-- E-011-be-3: get_today の予定の計算（受入条件 8〜10。F-0824・F-0825・F-0826）
-- p_at を渡して確かめ、今日の日付に頼らない。境界の全件は E-011_schedule_cases.sql（例の表）が確かめるので、
-- ここは条件 8 の項目を全部と、9・10 の代表を 1 つずつ。day_start_hour の切り替えを必ず入れる
begin;
create extension if not exists pgtap with schema extensions;
select plan(39);

-- 準備 -----------------------------------------------------------------------
-- 家族 A（day_start_hour 4）・家族 B（day_start_hour 7）・家族 C（day_start_hour 0）
insert into auth.users (id, email) values
  ('e0113100-0000-4000-8000-0000000000a1', 'e011-today-sch-a1@example.test'),
  ('e0113100-0000-4000-8000-0000000000b1', 'e011-today-sch-b1@example.test'),
  ('e0113100-0000-4000-8000-0000000000c1', 'e011-today-sch-c1@example.test');

insert into public.families (id, name, timezone, day_start_hour) values
  ('e0113000-0000-4000-8000-00000000000a', 'today sch A', 'Asia/Tokyo', 4),
  ('e0113000-0000-4000-8000-00000000000b', 'today sch B', 'Asia/Tokyo', 7),
  ('e0113000-0000-4000-8000-00000000000c', 'today sch C', 'Asia/Tokyo', 0);

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0113200-0000-4000-8000-0000000000a1', 'e0113000-0000-4000-8000-00000000000a',
   'e0113100-0000-4000-8000-0000000000a1', 'adult A', 'preset1', 'adult'),
  ('e0113200-0000-4000-8000-0000000000b1', 'e0113000-0000-4000-8000-00000000000b',
   'e0113100-0000-4000-8000-0000000000b1', 'adult B', 'preset1', 'adult'),
  ('e0113200-0000-4000-8000-0000000000c1', 'e0113000-0000-4000-8000-00000000000c',
   'e0113100-0000-4000-8000-0000000000c1', 'adult C', 'preset1', 'adult');

-- 規則を直接入れる（編集の RPC は別タスク）。引数は private.rule_json と同じ並び
create function pg_temp.add_routine(
  p_family uuid, p_title text, p_freq text, p_interval integer, p_weekdays integer[], p_month_day integer,
  p_week_of_month integer, p_weekday integer, p_month integer, p_start date, p_until date, p_count integer,
  p_archived boolean default false
) returns void language sql as $$
  insert into public.routines (family_id, title, icon, rule, sort_order, archived_at)
  values (
    p_family, p_title, 'drop',
    private.rule_json(p_freq, p_interval, p_weekdays, p_month_day, p_week_of_month, p_weekday, p_month,
      p_start, p_until, p_count),
    1, case when p_archived then now() else null end
  );
$$;

do $$
declare
  a constant uuid := 'e0113000-0000-4000-8000-00000000000a';
begin
  -- 条件 8
  perform pg_temp.add_routine(a, 'once', 'once', 1, null, null, null, null, null, date '2026-12-02', null, null);
  perform pg_temp.add_routine(a, 'daily 1', 'daily', 1, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine(a, 'daily 3', 'daily', 3, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine(a, 'weekly wed', 'weekly', 1, '{3}', null, null, null, null, date '2026-11-04', null, null);
  perform pg_temp.add_routine(a, 'weekly weekdays', 'weekly', 1, '{1,2,3,4,5}', null, null, null, null, date '2026-11-30', null, null);
  perform pg_temp.add_routine(a, 'weekly 2w mon wed fri', 'weekly', 2, '{1,3,5}', null, null, null, null, date '2026-12-02', null, null);
  perform pg_temp.add_routine(a, 'monthly day 2', 'monthly', 1, null, 2, null, null, null, date '2026-11-02', null, null);
  perform pg_temp.add_routine(a, 'monthly 1st wed', 'monthly', 1, null, null, 1, 3, null, date '2026-11-01', null, null);
  perform pg_temp.add_routine(a, 'monthly last wed', 'monthly', 1, null, null, -1, 3, null, date '2026-11-01', null, null);
  perform pg_temp.add_routine(a, 'monthly 3m day 15', 'monthly', 3, null, 15, null, null, null, date '2026-09-15', null, null);
  perform pg_temp.add_routine(a, 'yearly dec 2', 'yearly', 1, null, 2, null, null, 12, date '2025-12-02', null, null);
  perform pg_temp.add_routine(a, 'anytime', 'anytime', 1, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine(a, 'starts later', 'daily', 1, null, null, null, null, null, date '2026-12-05', null, null);
  perform pg_temp.add_routine(a, 'archived', 'daily', 1, null, null, null, null, null, date '2026-12-01', null, null, true);
  perform pg_temp.add_routine(a, 'weekly wed start tue', 'weekly', 1, '{3}', null, null, null, null, date '2026-12-01', null, null);
  -- 条件 9 の代表（月末）・条件 10 の代表（until・count）
  perform pg_temp.add_routine(a, 'monthly day 31', 'monthly', 1, null, 31, null, null, null, date '2026-11-30', null, null);
  perform pg_temp.add_routine(a, 'until', 'daily', 1, null, null, null, null, null, date '2026-12-01', date '2026-12-03', null);
  perform pg_temp.add_routine(a, 'count 3', 'daily', 1, null, null, null, null, null, date '2026-12-01', null, 3);
  -- 日付の切り替え用（家族ごとに「2026-12-02 の 1 日だけ」）
  perform pg_temp.add_routine(a, 'cut 12-01', 'once', 1, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine(a, 'cut 12-02', 'once', 1, null, null, null, null, null, date '2026-12-02', null, null);
  perform pg_temp.add_routine('e0113000-0000-4000-8000-00000000000b', 'cut 12-01', 'once', 1, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine('e0113000-0000-4000-8000-00000000000b', 'cut 12-02', 'once', 1, null, null, null, null, null, date '2026-12-02', null, null);
  perform pg_temp.add_routine('e0113000-0000-4000-8000-00000000000c', 'cut 12-01', 'once', 1, null, null, null, null, null, date '2026-12-01', null, null);
  perform pg_temp.add_routine('e0113000-0000-4000-8000-00000000000c', 'cut 12-02', 'once', 1, null, null, null, null, null, date '2026-12-02', null, null);
end;
$$;

-- 担当者は全部に 1 人（get_today は担当者がいなくても行を返すが、実際の形に合わせる）
insert into public.routine_assignees (family_id, routine_id, member_id)
select r.family_id, r.id, m.id
from public.routines r
join public.members m on m.family_id = r.family_id
where r.family_id in (
  'e0113000-0000-4000-8000-00000000000a', 'e0113000-0000-4000-8000-00000000000b',
  'e0113000-0000-4000-8000-00000000000c'
);

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- その家族の p_from〜p_to の各日（その日の昼 12:00 JST を p_at に渡す）に、その名前の行が出る日の配列
create function pg_temp.days(p_family uuid, p_title text, p_from date, p_to date) returns date[]
language sql as $$
  select coalesce(array_agg(d order by d), '{}'::date[])
  from (select p_from + g as d from generate_series(0, p_to - p_from) g) days
  where exists (
    select 1
    from jsonb_array_elements(
      public.get_today(p_family, ((d + time '12:00') at time zone 'Asia/Tokyo'))->'rows'
    ) r
    where r ->> 'title' = p_title
  );
$$;

create function pg_temp.titles(p_family uuid, p_at timestamptz) returns text[]
language sql as $$
  select coalesce(array_agg(r ->> 'title' order by r ->> 'title'), '{}'::text[])
  from jsonb_array_elements(public.get_today(p_family, p_at)->'rows') r;
$$;

set local role authenticated;
select pg_temp.sign_in('e0113100-0000-4000-8000-0000000000a1');

-- 条件 8: 基本 ---------------------------------------------------------------
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'once', '2026-11-30', '2026-12-05'),
  array['2026-12-02']::date[], 'AC8: once shows only on start_date (scheduled)');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'daily 1', '2026-11-30', '2026-12-04'),
  array['2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04']::date[], 'AC8: daily interval 1 shows every day from start_date');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'daily 3', '2026-11-30', '2026-12-10'),
  array['2026-12-01', '2026-12-04', '2026-12-07', '2026-12-10']::date[], 'AC8: daily interval 3 shows every 3rd day from start_date');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'weekly wed', '2026-11-30', '2026-12-17'),
  array['2026-12-02', '2026-12-09', '2026-12-16']::date[], 'AC8: weekly on Wednesday');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'weekly weekdays', '2026-11-28', '2026-12-07'),
  array['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04', '2026-12-07']::date[],
  'AC8: weekly Mon-Fri skips Saturday and Sunday');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'weekly 2w mon wed fri', '2026-11-30', '2026-12-18'),
  array['2026-12-02', '2026-12-04', '2026-12-14', '2026-12-16', '2026-12-18']::date[],
  'AC8: every 2 weeks Mon/Wed/Fri: start week and 2 weeks later; Monday of the start week is not scheduled');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'monthly day 2', '2026-11-30', '2027-01-05'),
  array['2026-12-02', '2027-01-02']::date[], 'AC8: monthly on the 2nd');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'monthly 1st wed', '2026-11-28', '2027-01-10'),
  array['2026-12-02', '2027-01-06']::date[], 'AC8: monthly on the 1st Wednesday');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'monthly last wed', '2026-11-28', '2027-01-31'),
  array['2026-12-30', '2027-01-27']::date[], 'AC8: monthly on the last Wednesday');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'monthly 3m day 15', '2026-11-01', '2027-04-01'),
  array['2026-12-15', '2027-03-15']::date[], 'AC8: every 3 months on the 15th');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'yearly dec 2', '2026-11-30', '2027-12-05'),
  array['2026-12-02', '2027-12-02']::date[], 'AC8: yearly on Dec 2 (not Dec 3, not the previous Dec 1)');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'anytime', '2026-11-30', '2026-12-03'),
  array['2026-12-01', '2026-12-02', '2026-12-03']::date[], 'AC8: anytime shows every day from start_date');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'anytime', '2027-06-01', '2027-06-01'),
  array['2027-06-01']::date[], 'AC8: anytime keeps showing long after start_date');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'starts later', '2026-12-03', '2026-12-07'),
  array['2026-12-05', '2026-12-06', '2026-12-07']::date[], 'AC8: nothing before start_date');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'archived', '2026-12-01', '2026-12-03'),
  '{}'::date[], 'AC8: an archived routine never shows');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'weekly wed start tue', '2026-11-30', '2026-12-10'),
  array['2026-12-02', '2026-12-09']::date[], 'AC8: start_date (Tuesday) that does not match "weekly Wed" is not shown; the next Wednesday is');

-- section は freq から決まる
select is(
  (select r ->> 'section'
   from jsonb_array_elements(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 'anytime'),
  'anytime', 'AC8: anytime has section anytime');
select is(
  (select r ->> 'section'
   from jsonb_array_elements(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 'once'),
  'scheduled', 'AC8: once has section scheduled (Q-029 A)');

-- 条件 9: 境界の代表（毎月 31 日）
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'monthly day 31', '2026-11-28', '2027-03-05'),
  array['2026-11-30', '2026-12-31', '2027-01-31', '2027-02-28']::date[],
  'AC9: monthly on the 31st shows on the last day of shorter months (Nov 30, Feb 28) and nowhere else');

-- 条件 10: 終わりの代表
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'until', '2026-11-30', '2026-12-06'),
  array['2026-12-01', '2026-12-02', '2026-12-03']::date[], 'AC10: until day shows, the next day does not');
select is(pg_temp.days('e0113000-0000-4000-8000-00000000000a', 'count 3', '2026-11-30', '2026-12-06'),
  array['2026-12-01', '2026-12-02', '2026-12-03']::date[], 'AC10: count 3 daily stops after the 3rd day (no stamps needed)');
select is(
  (select count(*) from public.routines where family_id = 'e0113000-0000-4000-8000-00000000000a'
     and title in ('until', 'count 3') and archived_at is null),
  2::bigint, 'AC10: finished routines stay unarchived in routines');

-- 日付の切り替え（day_start_hour）-------------------------------------------
-- 家族 A（4）: JST 03:59 は前日、04:00 は当日
select is(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-02 03:59+09')->>'date',
  '2026-12-01', 'day_start_hour 4: JST 03:59 is the previous day');
select is(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-02 04:00+09')->>'date',
  '2026-12-02', 'day_start_hour 4: JST 04:00 is the same day');
select is(
  array(select t from unnest(pg_temp.titles('e0113000-0000-4000-8000-00000000000a', '2026-12-02 03:59+09')) t where t like 'cut %'),
  array['cut 12-01'], 'day_start_hour 4: at 03:59 the previous day''s once shows, today''s does not');
select is(
  array(select t from unnest(pg_temp.titles('e0113000-0000-4000-8000-00000000000a', '2026-12-02 04:00+09')) t where t like 'cut %'),
  array['cut 12-02'], 'day_start_hour 4: at 04:00 today''s once shows, the previous day''s does not');
-- 日付をまたぐ UTC の境目でも家族の時刻で決まる
select is(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-01 18:59:59+00')->>'date',
  '2026-12-01', 'day_start_hour 4: UTC 18:59:59 (JST 03:59:59) is the previous day');
select is(public.get_today('e0113000-0000-4000-8000-00000000000a', '2026-12-01 19:00:00+00')->>'date',
  '2026-12-02', 'day_start_hour 4: UTC 19:00:00 (JST 04:00:00) is the same day');

-- 家族 B（7）: 06:59 は前日、07:00 は当日（04:00 でも切り替わらない）
select pg_temp.sign_in('e0113100-0000-4000-8000-0000000000b1');
select is(public.get_today('e0113000-0000-4000-8000-00000000000b', '2026-12-02 04:00+09')->>'date',
  '2026-12-01', 'day_start_hour 7: JST 04:00 is still the previous day');
select is(public.get_today('e0113000-0000-4000-8000-00000000000b', '2026-12-02 06:59+09')->>'date',
  '2026-12-01', 'day_start_hour 7: JST 06:59 is the previous day');
select is(public.get_today('e0113000-0000-4000-8000-00000000000b', '2026-12-02 07:00+09')->>'date',
  '2026-12-02', 'day_start_hour 7: JST 07:00 is the same day');
select is(
  array(select t from unnest(pg_temp.titles('e0113000-0000-4000-8000-00000000000b', '2026-12-02 06:59+09')) t),
  array['cut 12-01'], 'day_start_hour 7: at 06:59 only the previous day''s once shows');
select is(
  array(select t from unnest(pg_temp.titles('e0113000-0000-4000-8000-00000000000b', '2026-12-02 07:00+09')) t),
  array['cut 12-02'], 'day_start_hour 7: at 07:00 only today''s once shows');
select is(public.get_today('e0113000-0000-4000-8000-00000000000b', '2026-12-03 06:59+09')->>'date',
  '2026-12-02', 'day_start_hour 7: next day 06:59 is still the 2nd');

-- 家族 C（0）: 00:00 から当日
select pg_temp.sign_in('e0113100-0000-4000-8000-0000000000c1');
select is(public.get_today('e0113000-0000-4000-8000-00000000000c', '2026-12-01 23:59+09')->>'date',
  '2026-12-01', 'day_start_hour 0: JST 23:59 is the same day');
select is(public.get_today('e0113000-0000-4000-8000-00000000000c', '2026-12-02 00:00+09')->>'date',
  '2026-12-02', 'day_start_hour 0: JST 00:00 is the next day');
select is(
  array(select t from unnest(pg_temp.titles('e0113000-0000-4000-8000-00000000000c', '2026-12-02 00:00+09')) t),
  array['cut 12-02'], 'day_start_hour 0: at 00:00 only today''s once shows');

-- 戻り値の date は文字列 "YYYY-MM-DD"
select is(jsonb_typeof(public.get_today('e0113000-0000-4000-8000-00000000000c', '2026-12-02 12:00+09')->'date'),
  'string', 'date is a JSON string');
select is(jsonb_typeof(public.get_today('e0113000-0000-4000-8000-00000000000c', '2026-12-02 12:00+09')->'rows'),
  'array', 'rows is a JSON array');

reset role;
select * from finish();
rollback;
