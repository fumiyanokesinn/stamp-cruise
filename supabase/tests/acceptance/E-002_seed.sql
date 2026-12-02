-- E-002-be 受入（QA）条件 15: ローカル seed の行（F-0210。識別子は D-200 (backend PM)）
-- 押印の有無は見ない（e2e がテスト家族で押印する）。サインインは QA が /auth/v1/token で確かめ evidence に残す
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

select results_eq(
  $$select id, name, timezone, day_start_hour::int from public.families
    where id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002') order by id$$,
  $$values ('10000000-0000-4000-8000-000000000001'::uuid, 'テスト家族'::text, 'Asia/Tokyo'::text, 4),
           ('10000000-0000-4000-8000-000000000002'::uuid, 'からっぽ家族'::text, 'Asia/Tokyo'::text, 4)$$,
  'AC15: seed families テスト家族 and からっぽ家族 (Asia/Tokyo, 4)');

-- メンバーは固定順（created_at, id）で パパ・ママ・こども、からっぽ家族は おとな 1 人
select results_eq(
  $$select id, family_id, user_id, display_name, role from public.members
    where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
    order by family_id, created_at, id$$,
  $$values
    ('20000000-0000-4000-8000-000000000001'::uuid, '10000000-0000-4000-8000-000000000001'::uuid,
     '40000000-0000-4000-8000-000000000001'::uuid, 'パパ'::text, 'adult'::text),
    ('20000000-0000-4000-8000-000000000002'::uuid, '10000000-0000-4000-8000-000000000001'::uuid,
     '40000000-0000-4000-8000-000000000002'::uuid, 'ママ'::text, 'adult'::text),
    ('20000000-0000-4000-8000-000000000003'::uuid, '10000000-0000-4000-8000-000000000001'::uuid,
     null::uuid, 'こども'::text, 'child'::text),
    ('20000000-0000-4000-8000-000000000004'::uuid, '10000000-0000-4000-8000-000000000002'::uuid,
     '40000000-0000-4000-8000-000000000003'::uuid, 'おとな'::text, 'adult'::text)$$,
  'AC15: seed members in fixed order (パパ, ママ, こども / おとな)');

select results_eq(
  $$select id, title, frequency, archived_at is null from public.routines
    where family_id = '10000000-0000-4000-8000-000000000001' order by sort_order, id$$,
  $$values
    ('30000000-0000-4000-8000-000000000001'::uuid, '水を飲む'::text, 'daily'::text, true),
    ('30000000-0000-4000-8000-000000000002'::uuid, 'ストレッチ'::text, 'daily'::text, true),
    ('30000000-0000-4000-8000-000000000003'::uuid, '早めに寝る'::text, 'daily'::text, true),
    ('30000000-0000-4000-8000-000000000004'::uuid, '絵本を読む'::text, 'daily'::text, true)$$,
  'AC15: テスト家族 has 4 daily routines in order');

select is_empty(
  $$select 1 from public.routines where family_id = '10000000-0000-4000-8000-000000000002'$$,
  'AC15: からっぽ家族 has no routines');

select set_eq(
  $$select routine_id, member_id from public.routine_assignees
    where family_id = '10000000-0000-4000-8000-000000000001'$$,
  $$values
    ('30000000-0000-4000-8000-000000000001'::uuid, '20000000-0000-4000-8000-000000000002'::uuid),
    ('30000000-0000-4000-8000-000000000002'::uuid, '20000000-0000-4000-8000-000000000001'::uuid),
    ('30000000-0000-4000-8000-000000000003'::uuid, '20000000-0000-4000-8000-000000000001'::uuid),
    ('30000000-0000-4000-8000-000000000003'::uuid, '20000000-0000-4000-8000-000000000002'::uuid),
    ('30000000-0000-4000-8000-000000000003'::uuid, '20000000-0000-4000-8000-000000000003'::uuid),
    ('30000000-0000-4000-8000-000000000004'::uuid, '20000000-0000-4000-8000-000000000002'::uuid)$$,
  'AC15: assignees (水: ママ / ストレッチ: パパ / 寝る: 3 人 / 絵本: ママ) = 6 stamp circles');

select results_eq(
  $$select id, email::text from auth.users
    where id in ('40000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000002',
                 '40000000-0000-4000-8000-000000000003') order by id$$,
  $$values ('40000000-0000-4000-8000-000000000001'::uuid, 'test-papa@example.com'::text),
           ('40000000-0000-4000-8000-000000000002'::uuid, 'test-mama@example.com'::text),
           ('40000000-0000-4000-8000-000000000003'::uuid, 'test-empty@example.com'::text)$$,
  'AC15: three local test users with @example.com emails');

select is((select count(*)::int from auth.users
    where id in ('40000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000002',
                 '40000000-0000-4000-8000-000000000003')
      and encrypted_password is not null and encrypted_password <> '' and email_confirmed_at is not null),
  3, 'AC15: test users have a password and a confirmed email');

select is((select count(*)::int from auth.identities
    where provider = 'email' and user_id in ('40000000-0000-4000-8000-000000000001',
      '40000000-0000-4000-8000-000000000002', '40000000-0000-4000-8000-000000000003')),
  3, 'AC15: test users have an email identity');

-- 各家族の family_state がある（家族作成の trigger）
select is((select count(*)::int from public.family_state
    where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')),
  2, 'AC15: seed families have family_state rows');

select * from finish();
rollback;
