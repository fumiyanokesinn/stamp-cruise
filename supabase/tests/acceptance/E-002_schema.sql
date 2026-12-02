-- E-002-be 受入（QA）条件 1: 7 テーブルの列・制約（F-0200）。構造に加え、制約が実際に効くことを挙動で確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(44);

-- テーブル
select has_table('public', t, 'AC1: table public.' || t || ' exists')
from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) as t;

-- families
select has_column('public', 'families', c, 'AC1: families.' || c)
from unnest(array['id', 'name', 'timezone', 'day_start_hour']) as c;
select col_default_is('public', 'families', 'timezone', 'Asia/Tokyo'::text, 'AC1: families.timezone defaults to Asia/Tokyo');
select col_default_is('public', 'families', 'day_start_hour', '4', 'AC1: families.day_start_hour defaults to 4');

-- members
select has_column('public', 'members', c, 'AC1: members.' || c)
from unnest(array['id', 'family_id', 'user_id', 'role']) as c;
select col_is_null('public', 'members', 'user_id', 'AC1: members.user_id is nullable (child)');

-- routines
select has_column('public', 'routines', c, 'AC1: routines.' || c)
from unnest(array['id', 'family_id', 'frequency', 'sort_order', 'archived_at']) as c;

-- routine_assignees（D-105）
select has_column('public', 'routine_assignees', c, 'AC1: routine_assignees.' || c)
from unnest(array['routine_id', 'member_id']) as c;

-- stamps
select has_column('public', 'stamps', c, 'AC1: stamps.' || c)
from unnest(array['id', 'family_id', 'routine_id', 'member_id', 'date', 'client_id', 'created_by']) as c;
select col_is_unique('public', 'stamps', array['routine_id', 'member_id', 'date'], 'AC1: stamps UNIQUE(routine_id, member_id, date)');
select col_is_unique('public', 'stamps', array['client_id'], 'AC1: stamps UNIQUE(client_id)');

-- energy_ledger
select has_column('public', 'energy_ledger', c, 'AC1: energy_ledger.' || c)
from unnest(array['family_id', 'amount', 'reason', 'ref_id']) as c;

-- family_state
select col_is_pk('public', 'family_state', 'family_id', 'AC1: family_state primary key is family_id');
select has_column('public', 'family_state', 'energy_balance', 'AC1: family_state.energy_balance');

-- 挙動: 既定値・user_id の一意・子どもの null -----------------------------------
insert into auth.users (id, email) values
  ('ac020100-0000-4000-8000-000000000001', 'qa-e002-schema-1@example.test');

insert into public.families (id, name) values
  ('ac020000-0000-4000-8000-00000000000a', 'qa schema A'),
  ('ac020000-0000-4000-8000-00000000000b', 'qa schema B');

select results_eq(
  $$select timezone, day_start_hour::int from public.families where id = 'ac020000-0000-4000-8000-00000000000a'$$,
  $$values ('Asia/Tokyo'::text, 4)$$,
  'AC1: a family inserted without timezone/day_start_hour gets Asia/Tokyo and 4');

-- 子ども 2 人（user_id null）は同じ家族に並べられる
select lives_ok(
  $$insert into public.members (family_id, user_id, display_name, icon, role) values
      ('ac020000-0000-4000-8000-00000000000a', null, 'child 1', 'preset1', 'child'),
      ('ac020000-0000-4000-8000-00000000000a', null, 'child 2', 'preset2', 'child')$$,
  'AC1: two members with null user_id are allowed');

select lives_ok(
  $$insert into public.members (family_id, user_id, display_name, icon, role) values
      ('ac020000-0000-4000-8000-00000000000a', 'ac020100-0000-4000-8000-000000000001', 'adult', 'preset3', 'adult')$$,
  'AC1: an adult with a user_id joins family A');

-- 同じ user_id を別の家族にも入れると一意制約違反（D-032: 1 ユーザー 1 家族）
select throws_ok(
  $$insert into public.members (family_id, user_id, display_name, icon, role) values
      ('ac020000-0000-4000-8000-00000000000b', 'ac020100-0000-4000-8000-000000000001', 'adult again', 'preset4', 'adult')$$,
  '23505', null,
  'AC1: the same non-null user_id in another family is rejected (unique across families)');

select * from finish();
rollback;
