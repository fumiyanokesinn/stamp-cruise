-- E-011-be-3: get_today の行の中身と並び（受入条件 11。F-0827。D-142・D-204 (c)）
-- 予定の計算そのものは E-011_today_schedule.sql。ここは何が・どの順で・どの形で返るか
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);

-- 準備 -----------------------------------------------------------------------
-- 家族 R（day_start_hour 4。大人 1 人がログインする）・家族 S（別家族。同じ日に予定と押印がある）・家族 E（行なし）
insert into auth.users (id, email) values
  ('e0113500-0000-4000-8000-0000000000a1', 'e011-today-rows-r@example.test'),
  ('e0113500-0000-4000-8000-0000000000b1', 'e011-today-rows-s@example.test'),
  ('e0113500-0000-4000-8000-0000000000c1', 'e011-today-rows-e@example.test');

insert into public.families (id, name, timezone, day_start_hour) values
  ('e0113400-0000-4000-8000-00000000000a', 'today rows R', 'Asia/Tokyo', 4),
  ('e0113400-0000-4000-8000-00000000000b', 'today rows S', 'Asia/Tokyo', 4),
  ('e0113400-0000-4000-8000-00000000000c', 'today rows E', 'Asia/Tokyo', 4);

-- 家族 R のメンバー。作成順（created_at）は Rc → Rb → Ra で、id の順（Ra → Rb → Rc）とは逆
insert into public.members (id, family_id, user_id, display_name, icon, role, created_at) values
  ('e0113600-0000-4000-8000-0000000000c1', 'e0113400-0000-4000-8000-00000000000a',
   'e0113500-0000-4000-8000-0000000000a1', 'Rc', 'preset1', 'adult', '2026-11-01 00:00+09'),
  ('e0113600-0000-4000-8000-0000000000b1', 'e0113400-0000-4000-8000-00000000000a',
   null, 'Rb', 'preset2', 'child', '2026-11-02 00:00+09'),
  ('e0113600-0000-4000-8000-0000000000a1', 'e0113400-0000-4000-8000-00000000000a',
   null, 'Ra', 'preset3', 'child', '2026-11-03 00:00+09'),
  ('e0113600-0000-4000-8000-0000000000d1', 'e0113400-0000-4000-8000-00000000000b',
   'e0113500-0000-4000-8000-0000000000b1', 'Sd', 'preset1', 'adult', '2026-11-01 00:00+09'),
  ('e0113600-0000-4000-8000-0000000000e1', 'e0113400-0000-4000-8000-00000000000c',
   'e0113500-0000-4000-8000-0000000000c1', 'Ee', 'preset1', 'adult', '2026-11-01 00:00+09');

-- 規則を直接入れる（編集の RPC は別タスク）。2026-12-02（水曜）の予定日になる規則を freq ごとに作る
create function pg_temp.rule_for(p_freq text) returns jsonb language sql as $$
  select case p_freq
    when 'daily' then private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-01', null, null)
    when 'weekly' then private.rule_json('weekly', 1, array[3], null, null, null, null, date '2026-11-04', null, null)
    when 'monthly' then private.rule_json('monthly', 1, null, 2, null, null, null, date '2026-11-02', null, null)
    when 'yearly' then private.rule_json('yearly', 1, null, 2, null, null, 12, date '2025-12-02', null, null)
    when 'once' then private.rule_json('once', 1, null, null, null, null, null, date '2026-12-02', null, null)
    else private.rule_json('anytime', 1, null, null, null, null, null, date '2026-12-01', null, null)
  end;
$$;

create function pg_temp.add_routine(
  p_id text, p_family text, p_title text, p_freq text, p_sort integer, p_time text default null
) returns void language sql as $$
  insert into public.routines (id, family_id, title, icon, rule, time_of_day, sort_order)
  values (('e0113700-0000-4000-8000-' || p_id)::uuid, ('e0113400-0000-4000-8000-' || p_family)::uuid,
    p_title, 'drop', pg_temp.rule_for(p_freq), p_time, p_sort);
$$;

-- 時間帯なし: 区分の順（日 → 週 → 月 → 年 → 1 回）、区分の中は並び順。わざと逆順・並び順 0 で入れる
select pg_temp.add_routine('000000000001', '00000000000a', 'n-once', 'once', 1);
select pg_temp.add_routine('000000000002', '00000000000a', 'n-yearly', 'yearly', 1);
select pg_temp.add_routine('000000000003', '00000000000a', 'n-monthly', 'monthly', 1);
select pg_temp.add_routine('000000000004', '00000000000a', 'n-weekly', 'weekly', 0);
select pg_temp.add_routine('000000000005', '00000000000a', 'n-daily-a', 'daily', 2);
select pg_temp.add_routine('000000000006', '00000000000a', 'n-daily-b', 'daily', 1);
-- 時間帯あり
select pg_temp.add_routine('000000000011', '00000000000a', 't-23:30', 'daily', 1, '23:30');
select pg_temp.add_routine('000000000012', '00000000000a', 't-01:00', 'daily', 1, '01:00');
select pg_temp.add_routine('000000000013', '00000000000a', 't-00:00', 'daily', 1, '00:00');
select pg_temp.add_routine('000000000014', '00000000000a', 't-03:59', 'daily', 1, '03:59');
select pg_temp.add_routine('000000000015', '00000000000a', 't-04:00', 'daily', 1, '04:00');
select pg_temp.add_routine('000000000016', '00000000000a', 't-09:00-once', 'once', 1, '09:00');
select pg_temp.add_routine('000000000017', '00000000000a', 't-09:00-yearly', 'yearly', 1, '09:00');
select pg_temp.add_routine('000000000018', '00000000000a', 't-09:00-monthly', 'monthly', 1, '09:00');
select pg_temp.add_routine('000000000019', '00000000000a', 't-09:00-weekly', 'weekly', 0, '09:00');
select pg_temp.add_routine('00000000001a', '00000000000a', 't-09:00-daily-9', 'daily', 9, '09:00');
select pg_temp.add_routine('00000000001b', '00000000000a', 't-09:00-daily-3', 'daily', 3, '09:00');
-- anytime は最後。時間帯があっても並び順だけで並ぶ
select pg_temp.add_routine('000000000021', '00000000000a', 'a-b', 'anytime', 2);
select pg_temp.add_routine('000000000022', '00000000000a', 'a-a', 'anytime', 1, '23:00');
-- 出ないもの: 開始前・終わった・アーカイブ済み・今日でない曜日
insert into public.routines (id, family_id, title, icon, rule, sort_order, archived_at) values
  ('e0113700-0000-4000-8000-000000000031', 'e0113400-0000-4000-8000-00000000000a', 'x-archived', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-01', null, null), 1, now()),
  ('e0113700-0000-4000-8000-000000000032', 'e0113400-0000-4000-8000-00000000000a', 'x-finished-until', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-11-01', date '2026-12-01', null), 1, null),
  ('e0113700-0000-4000-8000-000000000033', 'e0113400-0000-4000-8000-00000000000a', 'x-finished-count', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-11-01', null, 3), 1, null),
  ('e0113700-0000-4000-8000-000000000034', 'e0113400-0000-4000-8000-00000000000a', 'x-finished-once', 'drop',
   private.rule_json('once', 1, null, null, null, null, null, date '2026-12-01', null, null), 1, null),
  ('e0113700-0000-4000-8000-000000000035', 'e0113400-0000-4000-8000-00000000000a', 'x-future', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-03', null, null), 1, null),
  ('e0113700-0000-4000-8000-000000000036', 'e0113400-0000-4000-8000-00000000000a', 'x-thursday', 'drop',
   private.rule_json('weekly', 1, array[4], null, null, null, null, date '2026-11-04', null, null), 1, null);

-- 家族 S の予定（同じ日・同じ形）と、家族 E は行なし
select pg_temp.add_routine('000000000041', '00000000000b', 's-daily', 'daily', 1);

-- 担当者: R の n-daily-b は 3 人、n-daily-a は Ra だけ、そのほかは Rc だけ。S の予定は Sd
insert into public.routine_assignees (family_id, routine_id, member_id)
select r.family_id, r.id, 'e0113600-0000-4000-8000-0000000000c1'
from public.routines r
where r.family_id = 'e0113400-0000-4000-8000-00000000000a'
  and r.id not in ('e0113700-0000-4000-8000-000000000005', 'e0113700-0000-4000-8000-000000000006');
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('e0113400-0000-4000-8000-00000000000a', 'e0113700-0000-4000-8000-000000000006', 'e0113600-0000-4000-8000-0000000000a1'),
  ('e0113400-0000-4000-8000-00000000000a', 'e0113700-0000-4000-8000-000000000006', 'e0113600-0000-4000-8000-0000000000c1'),
  ('e0113400-0000-4000-8000-00000000000a', 'e0113700-0000-4000-8000-000000000006', 'e0113600-0000-4000-8000-0000000000b1'),
  ('e0113400-0000-4000-8000-00000000000a', 'e0113700-0000-4000-8000-000000000005', 'e0113600-0000-4000-8000-0000000000a1'),
  ('e0113400-0000-4000-8000-00000000000b', 'e0113700-0000-4000-8000-000000000041', 'e0113600-0000-4000-8000-0000000000d1');

-- 押印: n-daily-b は Rc が今日（2026-12-02）・Rb が前日。t-23:30 の Rc は今日。S の Sd も今日
insert into public.stamps (id, family_id, routine_id, member_id, date, client_id, created_by) values
  ('e0113800-0000-4000-8000-000000000001', 'e0113400-0000-4000-8000-00000000000a',
   'e0113700-0000-4000-8000-000000000006', 'e0113600-0000-4000-8000-0000000000c1', '2026-12-02',
   'e0113900-0000-4000-8000-000000000001', 'e0113600-0000-4000-8000-0000000000c1'),
  ('e0113800-0000-4000-8000-000000000002', 'e0113400-0000-4000-8000-00000000000a',
   'e0113700-0000-4000-8000-000000000006', 'e0113600-0000-4000-8000-0000000000b1', '2026-12-01',
   'e0113900-0000-4000-8000-000000000002', 'e0113600-0000-4000-8000-0000000000c1'),
  ('e0113800-0000-4000-8000-000000000003', 'e0113400-0000-4000-8000-00000000000a',
   'e0113700-0000-4000-8000-000000000011', 'e0113600-0000-4000-8000-0000000000c1', '2026-12-02',
   'e0113900-0000-4000-8000-000000000003', 'e0113600-0000-4000-8000-0000000000c1'),
  ('e0113800-0000-4000-8000-000000000004', 'e0113400-0000-4000-8000-00000000000b',
   'e0113700-0000-4000-8000-000000000041', 'e0113600-0000-4000-8000-0000000000d1', '2026-12-02',
   'e0113900-0000-4000-8000-000000000004', 'e0113600-0000-4000-8000-0000000000d1');

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- 返ってきた順の名前の配列
create function pg_temp.ordered(p_family uuid, p_at timestamptz, p_prefix text default '') returns text[]
language sql as $$
  select coalesce(array_agg(r.v ->> 'title' order by r.n), '{}'::text[])
  from jsonb_array_elements(public.get_today(p_family, p_at)->'rows') with ordinality r (v, n)
  where r.v ->> 'title' like p_prefix || '%';
$$;

set local role authenticated;
select pg_temp.sign_in('e0113500-0000-4000-8000-0000000000a1');

-- 区分と並び -----------------------------------------------------------------
select is(pg_temp.ordered('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09', 'n-'),
  array['n-daily-b', 'n-daily-a', 'n-weekly', 'n-monthly', 'n-yearly', 'n-once'],
  'AC11: no time_of_day: section order daily, weekly, monthly, yearly, once, then sort_order inside a section');
select is(pg_temp.ordered('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09', 't-'),
  array['t-04:00', 't-09:00-daily-3', 't-09:00-daily-9', 't-09:00-weekly', 't-09:00-monthly',
        't-09:00-yearly', 't-09:00-once', 't-23:30', 't-00:00', 't-01:00', 't-03:59'],
  'AC11: with time_of_day: time order; times before day_start_hour (00:00, 01:00, 03:59) come after 23:30; same time by section then sort_order');
select is(pg_temp.ordered('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09', 'a-'),
  array['a-a', 'a-b'], 'AC11: anytime rows are in sort_order even if one has a time_of_day');
select is(pg_temp.ordered('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09'),
  array[
    'n-daily-b', 'n-daily-a', 'n-weekly', 'n-monthly', 'n-yearly', 'n-once',
    't-04:00', 't-09:00-daily-3', 't-09:00-daily-9', 't-09:00-weekly', 't-09:00-monthly',
    't-09:00-yearly', 't-09:00-once', 't-23:30', 't-00:00', 't-01:00', 't-03:59',
    'a-a', 'a-b'],
  'AC11: whole order is no-time, then timed, then anytime; finished, archived, future and other-weekday rows are absent');
select is(
  (select array_agg(r ->> 'section' order by n)
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows')
        with ordinality t (r, n)
   where r ->> 'title' in ('n-daily-b', 'a-a', 'a-b', 't-09:00-once')),
  array['scheduled', 'scheduled', 'anytime', 'anytime'], 'AC11: section is scheduled for freq other than anytime, anytime for anytime');

-- 家族の日付で並ぶ: 03:59 JST は前日。前日（12-01）の行だけが前日の順で出る
select is(pg_temp.ordered('e0113400-0000-4000-8000-00000000000a', '2026-12-02 03:59+09', 't-'),
  array['t-04:00', 't-09:00-daily-3', 't-09:00-daily-9', 't-23:30', 't-00:00', 't-01:00', 't-03:59'],
  'AC11: before day_start_hour the previous day''s list is used (no once/weekly/monthly/yearly rows of the 2nd)');

-- 各行の中身 -----------------------------------------------------------------
select is(
  (select r - 'assignees' - 'routine_id'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 't-09:00-weekly'),
  '{"title": "t-09:00-weekly", "icon": "drop", "freq": "weekly", "section": "scheduled", "time_of_day": "09:00", "sort_order": 0}'::jsonb,
  'AC11: a row carries title, icon, freq, section, time_of_day and sort_order');
select is(
  (select r ->> 'routine_id'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 't-09:00-weekly'),
  'e0113700-0000-4000-8000-000000000019', 'AC11: routine_id is the routine id');
select is(
  (select r -> 'time_of_day'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 'n-once'),
  'null'::jsonb, 'AC11: a row without a time has time_of_day JSON null');

-- 契約どおりのキー（E-012-be は追加だけ。ここで減らす・名前を変えると落ちる）
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')) k),
  array['all_done', 'date', 'rows'], 'AC11: top-level keys are all_done, date and rows');
select is(
  (select array_agg(k order by k)
   from jsonb_object_keys((public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows')->0) k),
  array['assignees', 'freq', 'icon', 'routine_id', 'section', 'sort_order', 'time_of_day', 'title'],
  'AC11: row keys are routine_id, title, icon, freq, section, time_of_day, sort_order, assignees');
select is(
  (select array_agg(k order by k)
   from jsonb_object_keys(((public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows')->0->'assignees')->0) k),
  array['member_id', 'stamp_id'], 'AC11: assignee keys are member_id and stamp_id');
select is(
  (select jsonb_typeof(r -> 'sort_order')
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r limit 1),
  'number', 'AC11: sort_order is a JSON number');

-- 担当者（メンバーの固定順 = 作成順）と今日の押印 -----------------------------
select is(
  (select array_agg(a ->> 'member_id' order by n)
   from jsonb_array_elements(
     (select r -> 'assignees'
      from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
      where r ->> 'title' = 'n-daily-b')) with ordinality t (a, n)),
  array['e0113600-0000-4000-8000-0000000000c1', 'e0113600-0000-4000-8000-0000000000b1', 'e0113600-0000-4000-8000-0000000000a1'],
  'AC11: assignees are in the members'' fixed order (created_at: Rc, Rb, Ra), not id order');
select is(
  (select r -> 'assignees'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 'n-daily-b'),
  '[{"member_id": "e0113600-0000-4000-8000-0000000000c1", "stamp_id": "e0113800-0000-4000-8000-000000000001"},
    {"member_id": "e0113600-0000-4000-8000-0000000000b1", "stamp_id": null},
    {"member_id": "e0113600-0000-4000-8000-0000000000a1", "stamp_id": null}]'::jsonb,
  'AC11: stamp_id is only today''s stamp: Rc has it, Rb''s stamp from the previous day and Ra''s missing stamp are null');
select is(
  (select r -> 'assignees'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 't-23:30'),
  '[{"member_id": "e0113600-0000-4000-8000-0000000000c1", "stamp_id": "e0113800-0000-4000-8000-000000000003"}]'::jsonb,
  'AC11: each routine has its own stamp_id for the same member');
select is(
  (select r -> 'assignees'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 'n-daily-a'),
  '[{"member_id": "e0113600-0000-4000-8000-0000000000a1", "stamp_id": null}]'::jsonb,
  'AC11: an unstamped pair has stamp_id null');
-- 押印の日付は p_at の家族の日付で決まる（前日の押印は前日の一覧に出る）
select is(
  (select r -> 'assignees' -> 1 ->> 'stamp_id'
   from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-01 12:00+09')->'rows') r
   where r ->> 'title' = 'n-daily-b'),
  'e0113800-0000-4000-8000-000000000002', 'AC11: with p_at on the previous day, the previous day''s stamp is returned');

-- 別家族の分が混じらない -------------------------------------------------------
select is(
  (select count(*) from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r
   where r ->> 'title' = 's-daily'),
  0::bigint, 'AC11: family R does not see family S''s routine');
select is(
  (select count(*) from jsonb_array_elements(public.get_today('e0113400-0000-4000-8000-00000000000a', '2026-12-02 12:00+09')->'rows') r,
     jsonb_array_elements(r -> 'assignees') a
   where a ->> 'stamp_id' = 'e0113800-0000-4000-8000-000000000004' or a ->> 'member_id' = 'e0113600-0000-4000-8000-0000000000d1'),
  0::bigint, 'AC11: family R does not see family S''s members or stamps');
select pg_temp.sign_in('e0113500-0000-4000-8000-0000000000b1');
select is(
  public.get_today('e0113400-0000-4000-8000-00000000000b', '2026-12-02 12:00+09')->'rows',
  '[{"routine_id": "e0113700-0000-4000-8000-000000000041", "title": "s-daily", "icon": "drop", "freq": "daily",
     "section": "scheduled", "time_of_day": null, "sort_order": 1,
     "assignees": [{"member_id": "e0113600-0000-4000-8000-0000000000d1", "stamp_id": "e0113800-0000-4000-8000-000000000004"}]}]'::jsonb,
  'AC11: family S sees exactly its own row and stamp, none of family R''s');

-- 行が無い家族は空の配列 -------------------------------------------------------
select pg_temp.sign_in('e0113500-0000-4000-8000-0000000000c1');
select is(public.get_today('e0113400-0000-4000-8000-00000000000c', '2026-12-02 12:00+09'),
  '{"date": "2026-12-02", "rows": [], "all_done": {"family": false, "members": [{"member_id": "e0113600-0000-4000-8000-0000000000e1", "all_done": false}]}}'::jsonb,
  'AC11: a family with nothing today returns an empty rows array');
-- 担当者のいない予定も行として返る（担当者は空の配列）
reset role;
insert into public.routines (id, family_id, title, icon, rule, sort_order) values
  ('e0113700-0000-4000-8000-000000000051', 'e0113400-0000-4000-8000-00000000000c', 'no assignee', 'drop',
   private.rule_json('daily', 1, null, null, null, null, null, date '2026-12-01', null, null), 1);
set local role authenticated;
select is(
  public.get_today('e0113400-0000-4000-8000-00000000000c', '2026-12-02 12:00+09')->'rows'->0->'assignees',
  '[]'::jsonb, 'AC11: a routine with no assignee rows returns an empty assignees array');

-- 読むだけ: 行を書かない -------------------------------------------------------
reset role;
select is(
  (select count(*) from public.stamps where family_id in
    ('e0113400-0000-4000-8000-00000000000a', 'e0113400-0000-4000-8000-00000000000b')),
  4::bigint, 'get_today does not write stamps');
select is(
  (select count(*) from public.energy_ledger where family_id in
    ('e0113400-0000-4000-8000-00000000000a', 'e0113400-0000-4000-8000-00000000000b')),
  0::bigint, 'get_today does not write energy_ledger');

select * from finish();
rollback;
