-- E-002-be: ローカル専用の seed（D-104・D-200）。db reset の後に 1 回だけ流す。本番には入れない

-- テストユーザー。パスワードはローカル専用の固定値
-- トークン系の text 列は NULL だと GoTrue が失敗するので '' にする
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  email_change_token_current, phone_change, phone_change_token, reauthentication_token
)
select
  '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
  extensions.crypt('stampcruise-local', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(),
  '', '', '', '',
  '', '', '', ''
from (values
  ('40000000-0000-4000-8000-000000000001'::uuid, 'test-papa@example.com'),
  ('40000000-0000-4000-8000-000000000002'::uuid, 'test-mama@example.com'),
  ('40000000-0000-4000-8000-000000000003'::uuid, 'test-empty@example.com')
) as u (id, email);

insert into auth.identities (provider, provider_id, user_id, identity_data, created_at, updated_at)
select
  'email', u.id::text, u.id,
  jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
  now(), now()
from auth.users u
where u.id in (
  '40000000-0000-4000-8000-000000000001',
  '40000000-0000-4000-8000-000000000002',
  '40000000-0000-4000-8000-000000000003'
);

-- family_state は families の trigger が作る
insert into public.families (id, name, timezone, day_start_hour) values
  ('10000000-0000-4000-8000-000000000001', 'テスト家族', 'Asia/Tokyo', 4),
  ('10000000-0000-4000-8000-000000000002', 'からっぽ家族', 'Asia/Tokyo', 4);

-- メンバーの固定順は created_at の昇順
insert into public.members (id, family_id, user_id, display_name, icon, role, created_at) values
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
   '40000000-0000-4000-8000-000000000001', 'パパ', 'preset1', 'adult', '2026-01-01 00:00:01+00'),
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001',
   '40000000-0000-4000-8000-000000000002', 'ママ', 'preset2', 'adult', '2026-01-01 00:00:02+00'),
  ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001',
   null, 'こども', 'preset3', 'child', '2026-01-01 00:00:03+00'),
  ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000002',
   '40000000-0000-4000-8000-000000000003', 'おとな', 'preset4', 'adult', '2026-01-01 00:00:04+00');

insert into public.routines (id, family_id, title, icon, frequency, sort_order) values
  ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '水を飲む', 'drop', 'daily', 1),
  ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001', 'ストレッチ', 'arrow.left.and.right', 'daily', 2),
  ('30000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001', '早めに寝る', 'moon.zzz', 'daily', 3),
  ('30000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000001', '絵本を読む', 'book', 'daily', 4);

insert into public.routine_assignees (family_id, routine_id, member_id) values
  -- 水を飲む: ママ
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002'),
  -- ストレッチ: パパ
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001'),
  -- 早めに寝る: パパ・ママ・こども
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000002'),
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003'),
  -- 絵本を読む: ママ
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000002');

-- E-011-be: ルーティン編集・押印の演出の UI テスト用（D-126・D-204 (g)）。へんしゅう家族はルーティン 0 件で、
-- E-011-ios・E-012-ios の UI テストが自分でルーティンを作って片づける。パスワードは上と同じローカル専用の固定値
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  email_change_token_current, phone_change, phone_change_token, reauthentication_token
)
select
  '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
  extensions.crypt('stampcruise-local', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(),
  '', '', '', '',
  '', '', '', ''
from (values
  ('40000000-0000-4000-8000-000000000004'::uuid, 'test-edit-a@example.com'),
  ('40000000-0000-4000-8000-000000000005'::uuid, 'test-edit-b@example.com')
) as u (id, email);

insert into auth.identities (provider, provider_id, user_id, identity_data, created_at, updated_at)
select
  'email', u.id::text, u.id,
  jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
  now(), now()
from auth.users u
where u.id in (
  '40000000-0000-4000-8000-000000000004',
  '40000000-0000-4000-8000-000000000005'
);

insert into public.families (id, name, timezone, day_start_hour) values
  ('10000000-0000-4000-8000-000000000003', 'へんしゅう家族', 'Asia/Tokyo', 4);

insert into public.members (id, family_id, user_id, display_name, icon, role, created_at) values
  ('20000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000003',
   '40000000-0000-4000-8000-000000000004', 'おとなA', 'preset5', 'adult', '2026-01-01 00:00:05+00'),
  ('20000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000003',
   '40000000-0000-4000-8000-000000000005', 'おとなB', 'preset6', 'adult', '2026-01-01 00:00:06+00'),
  ('20000000-0000-4000-8000-000000000007', '10000000-0000-4000-8000-000000000003',
   null, 'ちびっこ', 'preset7', 'child', '2026-01-01 00:00:07+00');
