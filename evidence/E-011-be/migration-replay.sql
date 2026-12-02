-- QA の 1 回だけの確認: 古い形の行がある状態で、E-011 の migration の実物を当てる（条件 13）。最後に rollback
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where
    (p.pronamespace = 'public'::regnamespace and p.proname in ('create_routine','update_routine','reorder_routines','archive_routine','get_today'))
    or (p.pronamespace = 'private'::regnamespace and p.proname in ('rule_json','parse_rule_date','rule_has','rule_int','days_in_month','month_occurrence','normalize_rule','is_scheduled','legacy_rule','routines_fill_rule','routine_json','clean_routine_title','check_routine_icon','check_time_of_day','check_routine_assignees'))
  loop execute 'drop function ' || f.sig || ' cascade'; end loop; end $$;
alter table public.routines drop column freq, drop column rule, drop column time_of_day, drop column client_id, drop column create_request;
insert into public.families (id, name, timezone, day_start_hour) values ('ac011000-0000-4000-8000-0000000000f1', 'QA replay', 'Asia/Tokyo', 4);
insert into public.routines (family_id, title, icon, frequency, weekdays, month_days, sort_order, created_at) values
  ('ac011000-0000-4000-8000-0000000000f1', 'd', 'drop', 'daily', null, null, 1, '2026-11-30 18:59:59+00'),
  ('ac011000-0000-4000-8000-0000000000f1', 'w', 'drop', 'weekly', '{5,1,3}', null, 2, '2026-11-30 19:00:00+00'),
  ('ac011000-0000-4000-8000-0000000000f1', 'm1', 'drop', 'monthly', null, '{31}', 3, '2026-11-30 19:00:00+00'),
  ('ac011000-0000-4000-8000-0000000000f1', 'm2', 'drop', 'monthly', null, '{20,5}', 4, '2026-11-30 19:00:00+00'),
  ('ac011000-0000-4000-8000-0000000000f1', 'i', 'drop', 'irregular', null, null, 5, '2026-11-30 19:00:00+00');
select hasnt_column('public', 'routines', 'rule', 'before: no rule column');
\ir schedule.txt
select is((select string_agg(concat_ws(' ', title, freq, rule ->> 'interval', coalesce(rule ->> 'weekdays', '-'), coalesce(rule ->> 'month_day', '-'), rule ->> 'start_date'), ' | ' order by sort_order)
  from public.routines where family_id = 'ac011000-0000-4000-8000-0000000000f1'),
  'd daily 1 - - 2026-11-30 | w weekly 1 [1, 3, 5] - 2026-12-01 | m1 monthly 1 - 31 2026-12-01 | m2 monthly 1 - 5 2026-12-01 | i anytime 1 - - 2026-12-01',
  'the real migration moves the old rows as D-145 says');
select is((select count(*)::int from public.routines where rule is null), 0, 'no row is left without a rule (seed rows included)');
select is((select count(*)::int from public.routines where private.normalize_rule(rule) is distinct from rule), 0, 'every moved rule is valid');
select is((select string_agg(title || ':' || freq, ',' order by sort_order) from public.routines where id::text like '30000000-%'), '水を飲む:daily,ストレッチ:daily,早めに寝る:daily,絵本を読む:daily', 'seed rows are daily');
select is((select count(*)::int from public.routines where family_id = 'ac011000-0000-4000-8000-0000000000f1' and time_of_day is null and client_id is null), 5, 'time_of_day and client_id are null');
select * from finish();
rollback;
