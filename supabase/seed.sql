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

-- E-020-be: 航行・到着・探索・ホームの航行表示の UI テスト用（D-132・D-148 (4)・D-209 (h)）。ローカル専用で migrations に入れない（本番に無い）。
-- 毎回新しい家族「航行テスト家族」と大人 2 人（パパ・ママ）を作り、p_state の状態まで進める。
--   before_departure: 目的地なし・到着なし / traveling: 01 へ p_progress/10（0〜9）/ arrived: 01 に到着して初回探索前 /
--   explored: 01 の初回探索済み。ほかの値は 22023
-- バーは報告と同じ内部の関数で進める。パスワードは上と同じローカル専用の固定値
create function public.test_create_voyage_family(p_state text, p_progress integer default 3) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_at timestamptz := clock_timestamp();
  v_adults jsonb := '[]'::jsonb;
  v_routines jsonb := '[]'::jsonb;
  v_index integer;
  v_user_id uuid;
  v_member_id uuid;
  v_routine_id uuid;
  v_email text;
  v_cue_id uuid;
begin
  if p_state is null or p_state not in ('before_departure', 'traveling', 'arrived', 'explored') then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  if p_state = 'traveling' and (p_progress is null or p_progress not between 0 and 9) then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  insert into public.families (name, timezone, day_start_hour)
  values ('航行テスト家族', 'Asia/Tokyo', 4)
  returning id into v_family_id;

  for v_index in 1..2 loop
    v_user_id := gen_random_uuid();
    v_email := 'test-voyage-' || v_user_id::text || '@example.com';

    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token, reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000', v_user_id, 'authenticated', 'authenticated', v_email,
      extensions.crypt('stampcruise-local', extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(),
      '', '', '', '',
      '', '', '', ''
    );

    insert into auth.identities (provider, provider_id, user_id, identity_data, created_at, updated_at)
    values (
      'email', v_user_id::text, v_user_id,
      jsonb_build_object('sub', v_user_id::text, 'email', v_email, 'email_verified', true),
      now(), now()
    );

    insert into public.members (family_id, user_id, display_name, icon, role, created_at)
    values (
      v_family_id, v_user_id, case v_index when 1 then 'パパ' else 'ママ' end,
      case v_index when 1 then 'preset1' else 'preset2' end, 'adult',
      v_at + (v_index * interval '1 millisecond')
    )
    returning id into v_member_id;

    v_adults := v_adults || jsonb_build_array(
      jsonb_build_object('user_id', v_user_id, 'member_id', v_member_id, 'email', v_email)
    );

    -- 標準のきっかけは members の trigger が作る
    select c.id into strict v_cue_id
    from public.cues c
    where c.member_id = v_member_id and c.standard_key = 'anytime';

    -- 報告していない毎日のやることを 1 人 2 つずつ
    insert into public.routines (family_id, member_id, cue_id, title, icon, frequency, sort_order)
    values (v_family_id, v_member_id, v_cue_id, case v_index when 1 then '水を飲む' else 'ストレッチ' end, 'drop', 'daily', v_index * 2 - 1)
    returning id into v_routine_id;
    insert into public.routine_assignees (family_id, routine_id, member_id) values (v_family_id, v_routine_id, v_member_id);
    v_routines := v_routines || jsonb_build_array(jsonb_build_object('routine_id', v_routine_id, 'member_id', v_member_id));

    insert into public.routines (family_id, member_id, cue_id, title, icon, frequency, sort_order)
    values (v_family_id, v_member_id, v_cue_id, case v_index when 1 then '早めに寝る' else '絵本を読む' end, 'moon.zzz', 'daily', v_index * 2)
    returning id into v_routine_id;
    insert into public.routine_assignees (family_id, routine_id, member_id) values (v_family_id, v_routine_id, v_member_id);
    v_routines := v_routines || jsonb_build_array(jsonb_build_object('routine_id', v_routine_id, 'member_id', v_member_id));
  end loop;

  if p_state <> 'before_departure' then
    perform private.start_first_voyage(v_family_id);

    perform private.advance_progress(
      v_family_id,
      case p_state
        when 'traveling' then p_progress
        else (select v.required from public.voyages v where v.family_id = v_family_id and v.planet_id = 'aquaris')
      end,
      gen_random_uuid()
    );

    if p_state = 'explored' then
      perform private.mark_first_explored(v_family_id, 'aquaris');
    end if;
  end if;

  return jsonb_build_object('family_id', v_family_id, 'adults', v_adults, 'routines', v_routines);
end;
$$;

revoke execute on function public.test_create_voyage_family(text, integer) from public;
grant execute on function public.test_create_voyage_family(text, integer) to anon, authenticated;

-- E-061-be: きっかけつきのやることの例。テスト家族のパパ 2 つ・ママ 1 つ。
-- 標準のきっかけは members の trigger が作る。rule は routines の trigger が毎日で埋める
insert into public.routines (id, family_id, member_id, cue_id, title, icon, sort_order)
select s.id, c.family_id, c.member_id, c.id, s.title, 'circle', s.sort_order
from (values
  ('30000000-0000-4000-8000-000000000011'::uuid, '20000000-0000-4000-8000-000000000001'::uuid, 'wake', '水を飲む', 1),
  ('30000000-0000-4000-8000-000000000012'::uuid, '20000000-0000-4000-8000-000000000001'::uuid, 'breakfast', '歯みがき', 2),
  ('30000000-0000-4000-8000-000000000013'::uuid, '20000000-0000-4000-8000-000000000002'::uuid, 'bath', 'ストレッチ', 1)
) as s (id, member_id, standard_key, title, sort_order)
join public.cues c on c.member_id = s.member_id and c.standard_key = s.standard_key;

-- E-062-be: seed の家族は setup_fixed_family を通らないので、最初の航行をここで作る（無いとバーが出ない）
select private.start_first_voyage(f.id) from public.families f;
