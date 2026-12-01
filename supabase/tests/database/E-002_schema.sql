-- E-002-be: 最小スキーマの形と制約（D-200）
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);

-- テーブル
select has_table('public', 'families', 'AC1: families exists');
select has_table('public', 'members', 'AC1: members exists');
select has_table('public', 'routines', 'AC1: routines exists');
select has_table('public', 'routine_assignees', 'AC1: routine_assignees exists');
select has_table('public', 'stamps', 'AC1: stamps exists');
select has_table('public', 'energy_ledger', 'AC1: energy_ledger exists');
select has_table('public', 'family_state', 'AC1: family_state exists');

-- 列と主キー
select has_column('public', 'members', 'user_id', 'AC1: members.user_id exists');
select col_is_null('public', 'members', 'user_id', 'AC1: members.user_id is nullable (child)');
select has_column('public', 'routines', 'frequency', 'AC1: routines.frequency exists');
select has_column('public', 'routines', 'sort_order', 'AC1: routines.sort_order exists');
select has_column('public', 'routines', 'archived_at', 'AC1: routines.archived_at exists');
select has_column('public', 'stamps', 'created_by', 'AC1: stamps.created_by exists');
select has_column('public', 'energy_ledger', 'ref_id', 'AC1: energy_ledger.ref_id exists');
select has_column('public', 'family_state', 'energy_balance', 'AC1: family_state.energy_balance exists');
select col_is_pk('public', 'families', 'id', 'AC1: families primary key');
select col_is_pk('public', 'members', 'id', 'AC1: members primary key');
select col_is_pk('public', 'routines', 'id', 'AC1: routines primary key');
select col_is_pk('public', 'routine_assignees', array['routine_id', 'member_id'], 'AC1: routine_assignees primary key');
select col_is_pk('public', 'stamps', 'id', 'AC1: stamps primary key');
select col_is_pk('public', 'energy_ledger', 'id', 'AC1: energy_ledger primary key');
select col_is_pk('public', 'family_state', 'family_id', 'AC1: family_state primary key is family_id');

-- UNIQUE と既定値
select col_is_unique('public', 'stamps', array['routine_id', 'member_id', 'date'], 'AC1: one stamp per routine, member, date');
select col_is_unique('public', 'stamps', array['client_id'], 'AC1: stamps.client_id is unique');
select col_is_unique('public', 'members', array['user_id'], 'AC1: members.user_id is unique across families');
select col_default_is('public', 'families', 'timezone', 'Asia/Tokyo'::text, 'AC1: families.timezone default');
select col_default_is('public', 'families', 'day_start_hour', '4'::text, 'AC1: families.day_start_hour default');

-- 家族を作ると family_state ができる
insert into public.families (id, name) values
  ('e0021000-0000-4000-8000-00000000000a', 'schema A'),
  ('e0021000-0000-4000-8000-00000000000b', 'schema B');

select results_eq(
  $$ select energy_balance from public.family_state
     where family_id in ('e0021000-0000-4000-8000-00000000000a', 'e0021000-0000-4000-8000-00000000000b') $$,
  $$ values (0), (0) $$,
  'AC1: inserting a family creates its family_state with balance 0'
);

insert into auth.users (id, email) values
  ('e0021100-0000-4000-8000-000000000001', 'e002-schema-1@example.test');

select throws_ok(
  $$ insert into public.members (family_id, user_id, display_name, icon, role)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021100-0000-4000-8000-000000000001', 'child', 'preset3', 'child') $$,
  '23514', null, 'AC1: a child member cannot have user_id'
);

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0021200-0000-4000-8000-00000000000a', 'e0021000-0000-4000-8000-00000000000a',
   'e0021100-0000-4000-8000-000000000001', 'adult A', 'preset1', 'adult'),
  ('e0021200-0000-4000-8000-00000000000b', 'e0021000-0000-4000-8000-00000000000b',
   null, 'adult B', 'preset2', 'adult');

select throws_ok(
  $$ insert into public.members (family_id, user_id, display_name, icon, role)
     values ('e0021000-0000-4000-8000-00000000000b', 'e0021100-0000-4000-8000-000000000001', 'again', 'preset1', 'adult') $$,
  '23505', null, 'AC1: a user cannot belong to a second family'
);

insert into public.routines (id, family_id, title, icon, sort_order) values
  ('e0021300-0000-4000-8000-00000000000a', 'e0021000-0000-4000-8000-00000000000a', 'routine A', 'drop', 1),
  ('e0021300-0000-4000-8000-00000000000b', 'e0021000-0000-4000-8000-00000000000b', 'routine B', 'drop', 1);

select throws_ok(
  $$ insert into public.routines (family_id, title, icon, sort_order, frequency)
     values ('e0021000-0000-4000-8000-00000000000a', 'bad', 'drop', 2, 'yearly') $$,
  '23514', null, 'AC1: unknown routine frequency is rejected'
);

select throws_ok(
  $$ update public.families set day_start_hour = 24 where id = 'e0021000-0000-4000-8000-00000000000a' $$,
  '23514', null, 'AC1: day_start_hour above 23 is rejected'
);

-- 別の家族のメンバー・ルーティンは複合外部キーで拒否
select throws_ok(
  $$ insert into public.routine_assignees (family_id, routine_id, member_id)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021300-0000-4000-8000-00000000000a',
             'e0021200-0000-4000-8000-00000000000b') $$,
  '23503', null, 'AC1: assignee from another family is rejected'
);

select throws_ok(
  $$ insert into public.routine_assignees (family_id, routine_id, member_id)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021300-0000-4000-8000-00000000000b',
             'e0021200-0000-4000-8000-00000000000a') $$,
  '23503', null, 'AC1: assigning to a routine of another family is rejected'
);

select throws_ok(
  $$ insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021300-0000-4000-8000-00000000000a',
             'e0021200-0000-4000-8000-00000000000b', '2026-12-01', gen_random_uuid(),
             'e0021200-0000-4000-8000-00000000000a') $$,
  '23503', null, 'AC1: stamp for a member of another family is rejected'
);

select throws_ok(
  $$ insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021300-0000-4000-8000-00000000000b',
             'e0021200-0000-4000-8000-00000000000a', '2026-12-01', gen_random_uuid(),
             'e0021200-0000-4000-8000-00000000000a') $$,
  '23503', null, 'AC1: stamp on a routine of another family is rejected'
);

select throws_ok(
  $$ insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
     values ('e0021000-0000-4000-8000-00000000000a', 'e0021300-0000-4000-8000-00000000000a',
             'e0021200-0000-4000-8000-00000000000a', '2026-12-01', gen_random_uuid(),
             'e0021200-0000-4000-8000-00000000000b') $$,
  '23503', null, 'AC1: created_by from another family is rejected'
);

select * from finish();
rollback;
