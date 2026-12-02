-- E-010-be-2: 子どもの追加 add_child・メンバーの変更 update_member（契約は decisions の D-203 (b-1)(b-2)(d)）

-- 列・制約 (d) -----------------------------------------------------------------
-- client_id は add_child だけが入れる（大人と seed は null）
alter table public.members add column client_id uuid unique;
alter table public.members add constraint members_family_id_display_name_key unique (family_id, display_name);

-- 内部関数 -------------------------------------------------------------------

create function private.member_result(p_outcome text, p_member public.members) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'outcome', p_outcome,
    'member', jsonb_build_object(
      'id', p_member.id,
      'family_id', p_member.family_id,
      'user_id', p_member.user_id,
      'display_name', p_member.display_name,
      'icon', p_member.icon,
      'role', p_member.role,
      'created_at', p_member.created_at
    )
  );
$$;

-- RPC ------------------------------------------------------------------------

-- 判定順は D-203 (b-1) の (1)〜(8)。順序を入れ替えない。エラーのときは何も書かない
create function public.add_child(
  p_family_id uuid,
  p_display_name text,
  p_icon text,
  p_client_id uuid
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_name text;
  v_member public.members;
begin
  -- (1) 引数
  if p_family_id is null or p_display_name is null or p_icon is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック（存在しない家族も同じ）
  if not public.is_family_member(p_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  perform 1
  from public.family_state s
  where s.family_id = p_family_id
  for update;

  v_name := btrim(p_display_name, E' \t\r\n\f\v　');

  -- (4) 再送
  select * into v_member
  from public.members m
  where m.client_id = p_client_id;

  if found then
    if v_member.family_id = p_family_id
      and v_member.role = 'child'
      and v_member.display_name = v_name
      and v_member.icon = p_icon then
      return private.member_result('replayed', v_member);
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  -- (5) 値の検査
  if char_length(v_name) not between 1 and 10 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'display_name';
  end if;
  if p_icon not in ('preset1', 'preset2', 'preset3', 'preset4', 'preset5', 'preset6', 'preset7', 'preset8') then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'icon';
  end if;

  -- (6) 人数上限（D-113）
  if (select count(*) from public.members m where m.family_id = p_family_id) >= 8 then
    raise exception using errcode = 'SC010', message = 'member_limit';
  end if;

  -- (7) 表示名の重複
  if exists (
    select 1 from public.members m
    where m.family_id = p_family_id and m.display_name = v_name
  ) then
    raise exception using errcode = 'SC012', message = 'duplicate_display_name';
  end if;

  -- (8) 作成
  insert into public.members (family_id, user_id, display_name, icon, role, client_id, created_at)
  values (p_family_id, null, v_name, p_icon, 'child', p_client_id, clock_timestamp())
  on conflict (client_id) do nothing
  returning * into v_member;

  -- 別の家族が同じ client_id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  return private.member_result('created', v_member);
end;
$$;

-- 判定順は D-203 (b-2) の (1)〜(6)。順序を入れ替えない。エラーのときは何も書かない
create function public.update_member(
  p_member_id uuid,
  p_display_name text,
  p_icon text
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_name text;
  v_member public.members;
begin
  -- (1) 引数
  if p_member_id is null or p_display_name is null or p_icon is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック（メンバーが無い場合と別家族の場合を区別しない）
  select m.family_id into v_family_id
  from public.members m
  where m.id = p_member_id;

  if v_family_id is null or not public.is_family_member(v_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  perform 1
  from public.family_state s
  where s.family_id = v_family_id
  for update;

  select * into strict v_member
  from public.members m
  where m.id = p_member_id;

  v_name := btrim(p_display_name, E' \t\r\n\f\v　');

  -- (4) 値の検査
  if char_length(v_name) not between 1 and 10 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'display_name';
  end if;
  if p_icon not in ('preset1', 'preset2', 'preset3', 'preset4', 'preset5', 'preset6', 'preset7', 'preset8') then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'icon';
  end if;

  -- (5) 自分以外のメンバーとの重複
  if exists (
    select 1 from public.members m
    where m.family_id = v_family_id
      and m.id <> p_member_id
      and m.display_name = v_name
  ) then
    raise exception using errcode = 'SC012', message = 'duplicate_display_name';
  end if;

  -- (6) 変更なし／更新
  if v_member.display_name = v_name and v_member.icon = p_icon then
    return private.member_result('unchanged', v_member);
  end if;

  update public.members m
  set display_name = v_name,
      icon = p_icon
  where m.id = p_member_id
  returning * into v_member;

  return private.member_result('updated', v_member);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.member_result(text, public.members) from public, anon, authenticated;

revoke execute on function public.add_child(uuid, text, text, uuid) from public, anon;
revoke execute on function public.update_member(uuid, text, text) from public, anon;

grant execute on function public.add_child(uuid, text, text, uuid) to authenticated;
grant execute on function public.update_member(uuid, text, text) to authenticated;
