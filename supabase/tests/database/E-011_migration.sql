-- E-011-be-1: 既存の行の移し替え（D-145・条件 13。F-0829）。移し替えの関数 private.legacy_rule を E-002 の形の行
-- （frequency・weekdays・month_days）に当て、移し替えの前と後で同じ日に同じ予定が出ることを確かめる。
-- 「前」は D-125 の古い意味をこのファイルの中に別に書いて比べる。日付は渡した値で確かめる（今日に頼らない。seed の今日だけ例外）
begin;
create extension if not exists pgtap with schema extensions;
select plan(56);

-- D-125 の古い意味（移し替えの前）。daily は毎日、weekly は曜日、monthly は日付（その月に無い日は月末に出し、
-- 月末の重なりは 1 回）、irregular は毎日の「いつでも」。start より前は見ない
create function pg_temp.old_scheduled(p_freq text, p_weekdays integer[], p_month_days integer[], p_date date)
returns boolean
language plpgsql
as $$
declare
  v_last integer := extract(day from (date_trunc('month', p_date) + interval '1 month' - interval '1 day'))::integer;
begin
  if p_freq in ('daily', 'irregular') then
    return true;
  elsif p_freq = 'weekly' then
    return extract(isodow from p_date)::integer = any (p_weekdays);
  else
    return exists (select 1 from unnest(p_month_days) md where least(md, v_last) = extract(day from p_date)::integer);
  end if;
end;
$$;

insert into public.families (id, name, timezone, day_start_hour) values
  ('e0110000-0000-4000-8000-0000000000f1', 'E-011 migration JST', 'Asia/Tokyo', 4),
  ('e0110000-0000-4000-8000-0000000000f2', 'E-011 migration Auckland', 'Pacific/Auckland', 6);

-- E-002 の形の行（rule を渡さない）。created_at の家族の日付 2027-01-01（金曜）が start_date になる。
-- 後ろの 3 列は、移し替えの前の意味を比べるときの曜日・日付（曜日なしは開始日の曜日、日付が複数なら最小の日だけ）
insert into public.routines (id, family_id, title, icon, frequency, weekdays, month_days, sort_order, created_at) values
  ('e0110000-0000-4000-8000-000000000101', 'e0110000-0000-4000-8000-0000000000f1', 'daily', 'drop', 'daily', null, null, 1, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000102', 'e0110000-0000-4000-8000-0000000000f1', 'weekly 月水金', 'drop', 'weekly', '{1,3,5}', null, 2, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000103', 'e0110000-0000-4000-8000-0000000000f1', 'weekly 日', 'drop', 'weekly', '{7}', null, 3, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000104', 'e0110000-0000-4000-8000-0000000000f1', 'weekly 曜日なし', 'drop', 'weekly', null, null, 4, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000105', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 15', 'drop', 'monthly', null, '{15}', 5, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000106', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 31', 'drop', 'monthly', null, '{31}', 6, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000107', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 30', 'drop', 'monthly', null, '{30}', 7, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000108', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 29', 'drop', 'monthly', null, '{29}', 8, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-000000000109', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 20 と 5', 'drop', 'monthly', null, '{20,5}', 9, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-00000000010a', 'e0110000-0000-4000-8000-0000000000f1', 'monthly 日付なし', 'drop', 'monthly', null, null, 10, '2027-01-01 12:00+09'),
  ('e0110000-0000-4000-8000-00000000010b', 'e0110000-0000-4000-8000-0000000000f1', 'irregular', 'drop', 'irregular', null, null, 11, '2027-01-01 12:00+09');

-- rule なしの insert が埋まる（before insert の trigger）-------------------------------

select is(
  (select count(*) from public.routines where family_id = 'e0110000-0000-4000-8000-0000000000f1' and rule is not null),
  11::bigint, 'insert without rule: every row got a rule'
);
select is(
  (select array_agg(freq order by sort_order) from public.routines where family_id = 'e0110000-0000-4000-8000-0000000000f1'),
  array['daily', 'weekly', 'weekly', 'weekly', 'monthly', 'monthly', 'monthly', 'monthly', 'monthly', 'monthly', 'anytime'],
  'insert without rule: freq follows the legacy frequency (irregular becomes anytime)'
);
select is(
  (select count(*) from public.routines
   where family_id = 'e0110000-0000-4000-8000-0000000000f1' and rule ->> 'start_date' = '2027-01-01'),
  11::bigint, 'insert without rule: start_date is the family date of created_at'
);
select is(
  (select count(*) from public.routines
   where family_id = 'e0110000-0000-4000-8000-0000000000f1'
     and (rule ->> 'interval' <> '1' or time_of_day is not null or client_id is not null or create_request is not null
          or rule -> 'until' <> 'null'::jsonb or rule -> 'count' <> 'null'::jsonb)),
  0::bigint, 'insert without rule: interval 1, no until/count/time_of_day/client_id'
);
select is(
  (select count(*) from public.routines r
   where r.family_id = 'e0110000-0000-4000-8000-0000000000f1' and private.normalize_rule(r.rule) is distinct from r.rule),
  0::bigint, 'insert without rule: every filled rule is already in normalized form'
);

-- 規則の値（D-145）-------------------------------------------------------------------

select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000101'),
  '{"freq":"daily","interval":1,"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy daily -> daily, interval 1');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000102'),
  '{"freq":"weekly","interval":1,"weekdays":[1,3,5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy weekly {1,3,5} -> weekly with the same weekdays');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000103'),
  '{"freq":"weekly","interval":1,"weekdays":[7],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy weekly {7} -> weekly Sunday');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000104'),
  '{"freq":"weekly","interval":1,"weekdays":[5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy weekly without weekdays -> the weekday of start_date (Friday)');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000105'),
  '{"freq":"monthly","interval":1,"weekdays":null,"month_day":15,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy monthly {15} -> monthly month_day 15');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000106'),
  '{"freq":"monthly","interval":1,"weekdays":null,"month_day":31,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy monthly {31} -> monthly month_day 31');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000109'),
  '{"freq":"monthly","interval":1,"weekdays":null,"month_day":5,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy monthly {20,5} -> only the smallest day (5)');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-00000000010a'),
  '{"freq":"monthly","interval":1,"weekdays":null,"month_day":1,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy monthly without days -> the day of start_date (1)');
select is((select rule from public.routines where id = 'e0110000-0000-4000-8000-00000000010b'),
  '{"freq":"anytime","interval":1,"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2027-01-01","until":null,"count":null}'::jsonb,
  'legacy irregular -> anytime');

-- 同じ関数を直接当てても、既存の行を更新する形でも同じ（trigger と更新が 1 つの関数）
select is(
  (select count(*) from public.routines r
   where r.family_id = 'e0110000-0000-4000-8000-0000000000f1'
     and r.rule is distinct from private.legacy_rule(r.frequency, r.weekdays, r.month_days, date '2027-01-01')),
  0::bigint, 'legacy_rule applied directly gives the rule the insert trigger filled in'
);
create temp table before_update on commit drop as
select id, rule from public.routines where family_id = 'e0110000-0000-4000-8000-0000000000f1';
update public.routines r
set rule = private.legacy_rule(r.frequency, r.weekdays, r.month_days, private.family_date(r.family_id, r.created_at))
where r.family_id = 'e0110000-0000-4000-8000-0000000000f1';
select is(
  (select count(*) from public.routines r join before_update b using (id) where r.rule is distinct from b.rule),
  0::bigint, 'migrating existing rows (update with legacy_rule) gives the same rules'
);
select is(
  (select count(*) from public.routines r join before_update b using (id)
   where r.freq is distinct from b.rule ->> 'freq'),
  0::bigint, 'freq follows the migrated rule'
);

-- 開始日は created_at の「家族の日付」（UTC の日付でも端末の日付でもない）
select is(
  (select private.legacy_rule('daily', null, null, private.family_date(id, '2026-12-31 18:30:00+00')) ->> 'start_date'
   from public.families where id = 'e0110000-0000-4000-8000-0000000000f1'),
  '2026-12-31', 'family date: JST 2027-01-01 03:30 (day_start_hour 4) is 2026-12-31, not the JST or UTC+9 date'
);
select is(
  (select private.family_date(id, '2027-01-01 17:30:00+00') from public.families where id = 'e0110000-0000-4000-8000-0000000000f2'),
  date '2027-01-02', 'family date: Auckland 2027-01-02 06:30 (day_start_hour 6) is 2027-01-02, not the UTC date 2027-01-01'
);
insert into public.routines (id, family_id, title, icon, frequency, sort_order, created_at) values
  ('e0110000-0000-4000-8000-000000000201', 'e0110000-0000-4000-8000-0000000000f1', 'jst 03:30', 'drop', 'daily', 20, '2026-12-31 18:30:00+00'),
  ('e0110000-0000-4000-8000-000000000202', 'e0110000-0000-4000-8000-0000000000f1', 'jst 04:00', 'drop', 'daily', 21, '2026-12-31 19:00:00+00'),
  ('e0110000-0000-4000-8000-000000000203', 'e0110000-0000-4000-8000-0000000000f2', 'auckland 06:30', 'drop', 'daily', 22, '2027-01-01 17:30:00+00'),
  ('e0110000-0000-4000-8000-000000000204', 'e0110000-0000-4000-8000-0000000000f2', 'auckland 05:30', 'drop', 'daily', 23, '2027-01-01 16:30:00+00');
select is((select rule ->> 'start_date' from public.routines where id = 'e0110000-0000-4000-8000-000000000201'),
  '2026-12-31', 'insert without rule: 03:30 JST belongs to the previous family day');
select is((select rule ->> 'start_date' from public.routines where id = 'e0110000-0000-4000-8000-000000000202'),
  '2027-01-01', 'insert without rule: 04:00 JST is the next family day');
select is((select rule ->> 'start_date' from public.routines where id = 'e0110000-0000-4000-8000-000000000203'),
  '2027-01-02', 'insert without rule: day_start_hour 6 family at 06:30 local');
select is((select rule ->> 'start_date' from public.routines where id = 'e0110000-0000-4000-8000-000000000204'),
  '2027-01-01', 'insert without rule: day_start_hour 6 family at 05:30 local is the previous day');

-- 移し替えの前と後で同じ日に同じ予定が出る（2027-01-01〜2028-04-30。閏年の 2 月と 30/31 日の月末をまたぐ）----

-- 前: 古い意味（曜日なしは開始日の曜日、日付が複数なら最小の日だけ、の読み方で渡す）
create temp table compare_rows (id uuid, freq text, weekdays integer[], month_days integer[], expected_count integer)
on commit drop;
insert into compare_rows values
  ('e0110000-0000-4000-8000-000000000101', 'daily', null, null, 486),
  ('e0110000-0000-4000-8000-000000000102', 'weekly', '{1,3,5}', null, 208),
  ('e0110000-0000-4000-8000-000000000103', 'weekly', '{7}', null, 70),
  ('e0110000-0000-4000-8000-000000000104', 'weekly', '{5}', null, 70),
  ('e0110000-0000-4000-8000-000000000105', 'monthly', null, '{15}', 16),
  ('e0110000-0000-4000-8000-000000000106', 'monthly', null, '{31}', 16),
  ('e0110000-0000-4000-8000-000000000107', 'monthly', null, '{30}', 16),
  ('e0110000-0000-4000-8000-000000000108', 'monthly', null, '{29}', 16),
  ('e0110000-0000-4000-8000-000000000109', 'monthly', null, '{5}', 16),
  ('e0110000-0000-4000-8000-00000000010a', 'monthly', null, '{1}', 16),
  ('e0110000-0000-4000-8000-00000000010b', 'irregular', null, null, 486);

select is(
  (select array_agg(d::text order by d)
   from public.routines r
   join compare_rows c on c.id = r.id
   cross join generate_series(date '2027-01-01', date '2028-04-30', interval '1 day') g (d)
   where r.id = c.id
     and pg_temp.old_scheduled(c.freq, c.weekdays, c.month_days, g.d::date)
       is distinct from private.is_scheduled(r.rule, g.d::date)
   having count(*) > 0),
  null::text[], 'before and after: no date differs for any of the 11 legacy shapes'
);
select is(
  (select count(*) from compare_rows c cross join generate_series(date '2027-01-01', date '2028-04-30', interval '1 day') g (d)
   where pg_temp.old_scheduled(c.freq, c.weekdays, c.month_days, g.d::date)),
  (select sum(expected_count) from compare_rows), 'before: the old meaning gives the expected number of scheduled dates'
);

-- 行ごと（前の予定日の数が期待値と同じで、後も同じ数）
select is(
  (select count(*) from generate_series(date '2027-01-01', date '2028-04-30', interval '1 day') g (d)
   where private.is_scheduled((select rule from public.routines where id = c.id), g.d::date)),
  c.expected_count::bigint,
  'after: scheduled days for ' || (select title from public.routines where id = c.id) || ' = ' || c.expected_count
)
from compare_rows c order by c.id;

-- 月末にずれる日付: 2 月の 28/29 日だけ、その月のほかの日には出ない
select is(
  (select array_agg(g.d::date::text order by g.d) from generate_series(date '2027-02-01', date '2027-02-28', interval '1 day') g (d)
   where private.is_scheduled((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000106'), g.d::date)),
  array['2027-02-28'], 'monthly 31 in Feb 2027 (non-leap) is only the 28th'
);
select is(
  (select array_agg(g.d::date::text order by g.d) from generate_series(date '2028-02-01', date '2028-02-29', interval '1 day') g (d)
   where private.is_scheduled((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000107'), g.d::date)),
  array['2028-02-29'], 'monthly 30 in Feb 2028 (leap) is only the 29th'
);
select is(
  (select array_agg(g.d::date::text order by g.d) from generate_series(date '2027-04-01', date '2027-04-30', interval '1 day') g (d)
   where private.is_scheduled((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000106'), g.d::date)),
  array['2027-04-30'], 'monthly 31 in a 30-day month is only the 30th'
);
-- 日付が複数の行は最小の日だけ（もう 1 つの日付 20 日は落ちる。D-145）
select is(
  (select array_agg(g.d::date::text order by g.d) from generate_series(date '2027-03-01', date '2027-03-31', interval '1 day') g (d)
   where private.is_scheduled((select rule from public.routines where id = 'e0110000-0000-4000-8000-000000000109'), g.d::date)),
  array['2027-03-05'], 'monthly {20,5} keeps only the smallest day: March 5th, not the 20th'
);
-- start_date より前は出ない（移し替えは作成の日から）
select is(
  (select count(*) from public.routines r cross join generate_series(date '2026-12-01', date '2026-12-31', interval '1 day') g (d)
   where r.family_id = 'e0110000-0000-4000-8000-0000000000f1' and r.rule ->> 'start_date' = '2027-01-01'
     and private.is_scheduled(r.rule, g.d::date)),
  0::bigint, 'nothing is scheduled before start_date (the creation day)'
);
-- 作成の日（start_date）の扱い: 今日から出る
select is(
  (select array_agg(r.sort_order order by r.sort_order) from public.routines r
   where r.family_id = 'e0110000-0000-4000-8000-0000000000f1' and r.sort_order <= 11
     and private.is_scheduled(r.rule, date '2027-01-01')),
  array[1, 2, 4, 10, 11], 'on start_date Friday the 1st: daily, 月水金, the Friday row, monthly-without-days (day 1) and irregular (anytime)'
);
select is(
  (select array_agg(r.sort_order order by r.sort_order) from public.routines r
   where r.family_id = 'e0110000-0000-4000-8000-0000000000f1' and r.sort_order <= 11
     and private.is_scheduled(r.rule, date '2027-01-02')),
  array[1, 11], 'on Saturday: only daily and anytime'
);

-- irregular は anytime（全達成に数えない側）に、daily・weekly・monthly はそれぞれの区分に
select is(
  (select array_agg(distinct freq order by freq) from public.routines
   where family_id = 'e0110000-0000-4000-8000-0000000000f1'),
  array['anytime', 'daily', 'monthly', 'weekly'], 'freq values after migration'
);

-- seed の家族の今日の予定が変わらない（seed の 4 件は daily。seed が入っているときだけ。今日に頼る唯一の箇所）
select is(
  (select count(*) from public.routines r
   where r.family_id = '10000000-0000-4000-8000-000000000001'
     and r.frequency = 'daily'
     and private.is_scheduled(r.rule, private.family_date(r.family_id, now()))),
  (select count(*) from public.routines where family_id = '10000000-0000-4000-8000-000000000001'),
  'seed family: every E-002 seed routine is scheduled today (same as the old daily meaning)'
);
select is(
  (select count(*) from public.routines where family_id = '10000000-0000-4000-8000-000000000001'),
  4::bigint, 'seed family: the four E-002 seed routines are still there'
);
select is(
  (select count(*) from public.routines
   where family_id = '10000000-0000-4000-8000-000000000001' and rule ->> 'freq' = 'daily' and rule ->> 'interval' = '1'),
  4::bigint, 'seed family: the four E-002 seed routines are daily with interval 1'
);

-- 古い列は残る（読まないだけ）
select has_column('public', 'routines', 'frequency', 'legacy column frequency is kept');
select has_column('public', 'routines', 'weekdays', 'legacy column weekdays is kept');
select has_column('public', 'routines', 'month_days', 'legacy column month_days is kept');
select is(
  (select count(*) from public.routines where id = 'e0110000-0000-4000-8000-000000000109' and month_days = '{20,5}'),
  1::bigint, 'legacy columns are not rewritten by the migration'
);

-- 不正な legacy の形でも旧 check のエラーのまま
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, frequency, sort_order)
     values ('e0110000-0000-4000-8000-0000000000f1', 'x', 'drop', 'hourly', 30) $$,
  '23514', null, 'an unknown legacy frequency still fails with the E-002 check error'
);
-- 範囲外の曜日・日付だけの行も壊れた規則にならない
select is(
  private.normalize_rule(private.legacy_rule('weekly', '{0,8}', null, date '2027-01-01')),
  private.legacy_rule('weekly', '{0,8}', null, date '2027-01-01'),
  'legacy weekly with only out-of-range weekdays still becomes a valid rule'
);
select is(
  private.normalize_rule(private.legacy_rule('monthly', null, '{0,32}', date '2027-01-31')),
  private.legacy_rule('monthly', null, '{0,32}', date '2027-01-31'),
  'legacy monthly with only out-of-range days still becomes a valid rule'
);
select is(private.legacy_rule('monthly', null, '{0,32}', date '2027-01-31') ->> 'month_day', '31',
  'legacy monthly with no usable day uses the day of start_date');
select is(private.legacy_rule('weekly', '{3,1,3}', null, date '2027-01-01') -> 'weekdays', '[1,3]'::jsonb,
  'legacy weekly weekdays are de-duplicated and ascending');

select * from finish();
rollback;
