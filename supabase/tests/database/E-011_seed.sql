-- E-011-be-1: へんしゅう家族の seed（D-126・D-204 (g)）の行と値。E-002 の seed の行は変わらない（E-002_seed.sql が確かめる）
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

select results_eq(
  $$ select id, name, timezone, day_start_hour from public.families
     where id = '10000000-0000-4000-8000-000000000003' $$,
  $$ values ('10000000-0000-4000-8000-000000000003'::uuid, 'へんしゅう家族'::text, 'Asia/Tokyo'::text, 4::smallint) $$,
  'seed: へんしゅう家族 (Asia/Tokyo, day_start_hour 4)'
);

select results_eq(
  $$ select id, display_name, role, user_id, icon from public.members
     where family_id = '10000000-0000-4000-8000-000000000003'
     order by created_at, id $$,
  $$ values
     ('20000000-0000-4000-8000-000000000005'::uuid, 'おとなA'::text, 'adult'::text,
      '40000000-0000-4000-8000-000000000004'::uuid, 'preset5'::text),
     ('20000000-0000-4000-8000-000000000006', 'おとなB', 'adult', '40000000-0000-4000-8000-000000000005', 'preset6'),
     ('20000000-0000-4000-8000-000000000007', 'ちびっこ', 'child', null, 'preset7') $$,
  'seed: へんしゅう家族 members in fixed order (おとなA, おとなB, ちびっこ)'
);

select is(
  (select count(distinct created_at) from public.members where family_id = '10000000-0000-4000-8000-000000000003'),
  3::bigint, 'seed: へんしゅう家族 member created_at values are distinct'
);

select results_eq(
  $$ select id, email::text, aud::text, role::text, email_confirmed_at is not null from auth.users
     where id in ('40000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000005')
     order by id $$,
  $$ values
     ('40000000-0000-4000-8000-000000000004'::uuid, 'test-edit-a@example.com'::text, 'authenticated'::text,
      'authenticated'::text, true),
     ('40000000-0000-4000-8000-000000000005', 'test-edit-b@example.com', 'authenticated', 'authenticated', true) $$,
  'seed: two test users'
);

select is(
  (select count(*) from auth.identities
   where user_id in ('40000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000005')
     and provider = 'email'),
  2::bigint, 'seed: both test users have an email identity'
);

-- パスワードは E-002 の seed と同じローカル専用の固定値
select is(
  (select count(*) from auth.users
   where id in ('40000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000005')
     and encrypted_password = extensions.crypt('stampcruise-local', encrypted_password)),
  2::bigint, 'seed: the test users use the same fixed local password as the E-002 seed'
);

select is(
  (select count(*) from public.routines where family_id = '10000000-0000-4000-8000-000000000003'),
  0::bigint, 'seed: へんしゅう家族 has no routines'
);

select is(
  (select energy_balance from public.family_state where family_id = '10000000-0000-4000-8000-000000000003'),
  0, 'seed: へんしゅう家族 family_state starts at 0'
);

-- E-002 の seed の家族は 4 件の daily のまま、今日の予定が変わらない（条件 13）。
-- seed の今日は db reset の日以後なので、判定日は家族の今日を使う（ここだけ今日の日付に頼る）
select results_eq(
  $$ select r.id, r.freq, private.is_scheduled(r.rule, private.family_date(r.family_id, now()))
     from public.routines r
     where r.family_id = '10000000-0000-4000-8000-000000000001'
     order by r.sort_order $$,
  $$ values
     ('30000000-0000-4000-8000-000000000001'::uuid, 'daily'::text, true),
     ('30000000-0000-4000-8000-000000000002', 'daily', true),
     ('30000000-0000-4000-8000-000000000003', 'daily', true),
     ('30000000-0000-4000-8000-000000000004', 'daily', true) $$,
  'seed: the four E-002 seed routines are daily and scheduled today'
);

select * from finish();
rollback;
