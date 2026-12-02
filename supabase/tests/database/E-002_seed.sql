-- E-002-be: ローカル seed の行の存在と値（D-104・D-200・D-201）。stamps の件数は見ない（e2e が押印する）
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

select results_eq(
  $$ select id, name, timezone, day_start_hour from public.families
     where id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
     order by id $$,
  $$ values
     ('10000000-0000-4000-8000-000000000001'::uuid, 'テスト家族'::text, 'Asia/Tokyo'::text, 4::smallint),
     ('10000000-0000-4000-8000-000000000002'::uuid, 'からっぽ家族', 'Asia/Tokyo', 4::smallint) $$,
  'seed: two families'
);

select results_eq(
  $$ select id, family_id, display_name, role, user_id, icon from public.members
     where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
     order by created_at, id $$,
  $$ values
     ('20000000-0000-4000-8000-000000000001'::uuid, '10000000-0000-4000-8000-000000000001'::uuid,
      'パパ'::text, 'adult'::text, '40000000-0000-4000-8000-000000000001'::uuid, 'preset1'::text),
     ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001',
      'ママ', 'adult', '40000000-0000-4000-8000-000000000002', 'preset2'),
     ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001',
      'こども', 'child', null, 'preset3'),
     ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000002',
      'おとな', 'adult', '40000000-0000-4000-8000-000000000003', 'preset4') $$,
  'seed: four members with role, user_id and icon in fixed order'
);

-- created_at が同じだと固定順が id 順に頼ってしまう
select is(
  (select count(distinct created_at) from public.members
   where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')),
  4::bigint,
  'seed: member created_at values are distinct'
);

select results_eq(
  $$ select id, family_id, title, icon, frequency, sort_order, archived_at is null from public.routines
     where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
     order by sort_order, id $$,
  $$ values
     ('30000000-0000-4000-8000-000000000001'::uuid, '10000000-0000-4000-8000-000000000001'::uuid,
      '水を飲む'::text, 'drop'::text, 'daily'::text, 1, true),
     ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001',
      'ストレッチ', 'arrow.left.and.right', 'daily', 2, true),
     ('30000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001',
      '早めに寝る', 'moon.zzz', 'daily', 3, true),
     ('30000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000001',
      '絵本を読む', 'book', 'daily', 4, true) $$,
  'seed: four daily routines in sort_order, none for the empty family'
);

select results_eq(
  $$ select a.routine_id, array_agg(a.member_id order by m.created_at, m.id)
     from public.routine_assignees a
     join public.members m on m.id = a.member_id
     where a.family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
     group by a.routine_id
     order by a.routine_id $$,
  $$ values
     ('30000000-0000-4000-8000-000000000001'::uuid,
      array['20000000-0000-4000-8000-000000000002']::uuid[]),
     ('30000000-0000-4000-8000-000000000002',
      array['20000000-0000-4000-8000-000000000001']::uuid[]),
     ('30000000-0000-4000-8000-000000000003',
      array['20000000-0000-4000-8000-000000000001',
            '20000000-0000-4000-8000-000000000002',
            '20000000-0000-4000-8000-000000000003']::uuid[]),
     ('30000000-0000-4000-8000-000000000004',
      array['20000000-0000-4000-8000-000000000002']::uuid[]) $$,
  'seed: assignees per routine (six pairs)'
);

select results_eq(
  $$ select u.id, u.email::text, u.email_confirmed_at is not null,
       i.provider, i.provider_id, i.identity_data ->> 'sub', i.identity_data ->> 'email',
       (i.identity_data ->> 'email_verified')::boolean
     from auth.users u
     left join auth.identities i on i.user_id = u.id
     where u.id in (
       '40000000-0000-4000-8000-000000000001',
       '40000000-0000-4000-8000-000000000002',
       '40000000-0000-4000-8000-000000000003')
     order by u.id $$,
  $$ values
     ('40000000-0000-4000-8000-000000000001'::uuid, 'test-papa@example.com'::text, true,
      'email'::text, '40000000-0000-4000-8000-000000000001'::text,
      '40000000-0000-4000-8000-000000000001'::text, 'test-papa@example.com'::text, true),
     ('40000000-0000-4000-8000-000000000002', 'test-mama@example.com', true,
      'email', '40000000-0000-4000-8000-000000000002',
      '40000000-0000-4000-8000-000000000002', 'test-mama@example.com', true),
     ('40000000-0000-4000-8000-000000000003', 'test-empty@example.com', true,
      'email', '40000000-0000-4000-8000-000000000003',
      '40000000-0000-4000-8000-000000000003', 'test-empty@example.com', true) $$,
  'seed: three confirmed test users with an email identity'
);

select results_eq(
  $$ select family_id, energy_balance from public.family_state
     where family_id in ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
     order by family_id $$,
  $$ values
     ('10000000-0000-4000-8000-000000000001'::uuid, 0),
     ('10000000-0000-4000-8000-000000000002'::uuid, 0) $$,
  'seed: family_state rows with balance 0'
);

select * from finish();
rollback;
