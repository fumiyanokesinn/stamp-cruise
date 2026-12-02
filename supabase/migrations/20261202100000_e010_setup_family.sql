-- E-010-be-1: 固定の家族を用意する関数 setup_fixed_family（契約は decisions の D-203 (a)・共通の値の検査）

-- 判定順は D-203 (a) の (1)〜(7)。順序を入れ替えない。エラーのときは何も書かない
create function public.setup_fixed_family(
  p_family_name text,
  p_adult1_user_id uuid,
  p_adult1_display_name text,
  p_adult1_icon text,
  p_adult2_user_id uuid,
  p_adult2_display_name text,
  p_adult2_icon text
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  -- 前後の空白（半角・全角スペース、タブ、改行）
  c_trim constant text := '^[ \t\r\n　]+|[ \t\r\n　]+$';
  v_family_name text;
  v_name1 text;
  v_name2 text;
  v_m1 public.members;
  v_m2 public.members;
  v_family_id uuid;
  v_member1_id uuid;
  v_member2_id uuid;
  v_at timestamptz;
begin
  -- (1) 呼び手（security definer の中の current_user は所有者になるので使わない）
  if coalesce(current_setting('role', true), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'not_service_role';
  end if;

  -- (2) 引数
  if p_family_name is null
    or p_adult1_user_id is null or p_adult1_display_name is null or p_adult1_icon is null
    or p_adult2_user_id is null or p_adult2_display_name is null or p_adult2_icon is null
    or p_adult1_user_id = p_adult2_user_id then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (3) 値の検査（detail は family_name → display_name → icon の順で最初の 1 つ）
  v_family_name := regexp_replace(p_family_name, c_trim, '', 'g');
  v_name1 := regexp_replace(p_adult1_display_name, c_trim, '', 'g');
  v_name2 := regexp_replace(p_adult2_display_name, c_trim, '', 'g');

  if char_length(v_family_name) not between 1 and 20 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'family_name';
  end if;
  if char_length(v_name1) not between 1 and 10 or char_length(v_name2) not between 1 and 10 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'display_name';
  end if;
  if p_adult1_icon !~ '^preset[1-8]$' or p_adult2_icon !~ '^preset[1-8]$' then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'icon';
  end if;

  if v_name1 = v_name2 then
    raise exception using errcode = 'SC012', message = 'duplicate_display_name';
  end if;

  -- (4) auth.users に無い id
  if not exists (select 1 from auth.users u where u.id = p_adult1_user_id)
    or not exists (select 1 from auth.users u where u.id = p_adult2_user_id) then
    raise exception using errcode = 'SC014', message = 'unknown_user';
  end if;

  -- (5) 直列化
  perform pg_advisory_xact_lock(hashtext('setup_fixed_family'));

  -- (6) 再送: 2 人とも同じ家族の大人で、固定順（created_at, id）で大人 1 が大人 2 より前
  -- 家族名・表示名・アイコンは比べない（E-016 で変えた後に手順を再実行しても同じ id を返す）
  select * into v_m1 from public.members m where m.user_id = p_adult1_user_id;
  select * into v_m2 from public.members m where m.user_id = p_adult2_user_id;

  if v_m1.id is not null
    and v_m2.id is not null
    and v_m1.family_id = v_m2.family_id
    and v_m1.role = 'adult'
    and v_m2.role = 'adult'
    and (v_m1.created_at, v_m1.id) < (v_m2.created_at, v_m2.id) then
    return jsonb_build_object(
      'outcome', 'replayed',
      'family_id', v_m1.family_id,
      'member_ids', jsonb_build_array(v_m1.id, v_m2.id)
    );
  end if;

  if v_m1.id is not null or v_m2.id is not null then
    raise exception using errcode = 'SC013', message = 'already_in_family';
  end if;

  -- (7) 作成（timezone・day_start_hour は列の既定値。family_state は trigger が残高 0 で作る）
  insert into public.families (name)
  values (v_family_name)
  returning id into v_family_id;

  v_at := clock_timestamp();

  insert into public.members (family_id, user_id, display_name, icon, role, created_at)
  values (v_family_id, p_adult1_user_id, v_name1, p_adult1_icon, 'adult', v_at)
  returning id into v_member1_id;

  insert into public.members (family_id, user_id, display_name, icon, role, created_at)
  values (v_family_id, p_adult2_user_id, v_name2, p_adult2_icon, 'adult', v_at + interval '1 millisecond')
  returning id into v_member2_id;

  return jsonb_build_object(
    'outcome', 'created',
    'family_id', v_family_id,
    'member_ids', jsonb_build_array(v_member1_id, v_member2_id)
  );
end;
$$;

-- 権限: service_role だけ（Supabase の既定権限で anon・authenticated にも付くので剥がす）
revoke execute on function public.setup_fixed_family(text, uuid, text, text, uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.setup_fixed_family(text, uuid, text, text, uuid, text, text)
  to service_role;
