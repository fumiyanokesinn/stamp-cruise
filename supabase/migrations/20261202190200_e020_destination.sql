-- E-020-be-1: 目的地の設定・解除と航行の読み取り（契約は D-209 (backend PM) (b)(c)(f)）
-- 目的地を決めた時点の残高は残高のまま残し、以後に入る分だけ進捗へ移す（D-079）

-- 航行の状態（get_voyage と set_destination・clear_destination の戻り値が同じ内容になるよう、ここで 1 か所に作る）。
-- 呼び手が家族チェックを済ませること。最後の 4 つの数は E-021-be が埋めるまで 0
create function private.voyage_view(p_family_id uuid) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'state', case
      when st.current_voyage_id is not null then 'traveling'
      when pending.planet_id is not null then 'arrived'
      else 'none'
    end,
    'energy_balance', st.energy_balance,
    'nebula', (
      select jsonb_build_object('id', n.id, 'number', n.number, 'name', n.name)
      from public.nebulae n
      order by n.number
      limit 1
    ),
    'destination', (
      select jsonb_build_object(
        'planet_id', cv.planet_id,
        'progress', cv.progress,
        'required', cv.required,
        'remaining', cv.required - cv.progress
      )
      from public.voyages cv
      where cv.id = st.current_voyage_id and cv.family_id = p_family_id
    ),
    'pending_planet_id', pending.planet_id,
    'last_arrived_planet_id', (
      select av.planet_id
      from public.voyages av
      where av.family_id = p_family_id and av.status = 'arrived'
      order by av.arrived_at desc, av.id
      limit 1
    ),
    'planets', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'planet_id', p.id,
          'number', p.number,
          'available', p.available,
          'name', p.name,
          'prefix', p.prefix,
          'description', p.description,
          'required', coalesce(v.required, p.required_energy),
          'explore_cost', p.explore_cost,
          'unlocked', private.planet_unlocked(p_family_id, p.id),
          'arrived', coalesce(v.status = 'arrived', false),
          'arrived_at', v.arrived_at,
          'explored', coalesce(v.explored_at is not null, false),
          'is_destination', coalesce(v.id = st.current_voyage_id, false),
          'progress', coalesce(v.progress, 0),
          'remaining', case when p.available then coalesce(v.required, p.required_energy) - coalesce(v.progress, 0) end,
          'species_total', 0,
          'common_total', 0,
          'species_found', 0,
          'common_found', 0
        )
        order by p.number
      )
      from public.planets p
      left join public.voyages v on v.planet_id = p.id and v.family_id = p_family_id
    ), '[]'::jsonb)
  )
  from public.family_state st
  left join lateral (
    select pv.planet_id
    from public.voyages pv
    where pv.family_id = p_family_id and pv.status = 'arrived' and pv.explored_at is null
    order by pv.arrived_at, pv.id
    limit 1
  ) pending on true
  where st.family_id = p_family_id;
$$;

-- 読むだけなのでロックしない
create function public.get_voyage(p_family_id uuid) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_family_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  if not public.is_family_member(p_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  return private.voyage_view(p_family_id);
end;
$$;

-- 判定順: (1) null (2) 家族チェック (3) family_state FOR UPDATE (4) client_id の再送 (5) 惑星が無い (6) 初回探索待ち
-- (7) 未解放 (8) 到着済み (9) 今と同じ（unchanged） (10) updated
create function public.set_destination(p_family_id uuid, p_planet_id text, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_caller_id uuid;
  v_current_id uuid;
  v_current_planet text;
  v_request private.destination_requests;
  v_voyage_id uuid;
  v_outcome text;
begin
  -- (1) 引数
  if p_family_id is null or p_planet_id is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック
  select m.id into v_caller_id
  from public.members m
  where m.family_id = p_family_id
    and m.user_id = (select auth.uid());

  if v_caller_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  select s.current_voyage_id into strict v_current_id
  from public.family_state s
  where s.family_id = p_family_id
  for update;

  -- (4) client_id の再送。同じ家族・同じ操作なら replayed（何も書かない）、違えば SC003
  select * into v_request
  from private.destination_requests r
  where r.client_id = p_client_id;

  if found then
    if v_request.family_id = p_family_id and v_request.planet_id is not distinct from p_planet_id then
      return jsonb_build_object('outcome', 'replayed', 'voyage', private.voyage_view(p_family_id));
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  -- (5) 惑星が無い
  if not exists (select 1 from public.planets p where p.id = p_planet_id) then
    raise exception using errcode = 'SC030', message = 'unknown_planet';
  end if;

  -- (6) 到着して初回探索がまだの惑星がある
  if exists (
    select 1
    from public.voyages v
    where v.family_id = p_family_id and v.status = 'arrived' and v.explored_at is null
  ) then
    raise exception using errcode = 'SC033', message = 'exploration_pending';
  end if;

  -- (7) 未解放（04・05 を含む）
  if not private.planet_unlocked(p_family_id, p_planet_id) then
    raise exception using errcode = 'SC031', message = 'planet_locked';
  end if;

  -- (8) 到着済み
  if exists (
    select 1
    from public.voyages v
    where v.family_id = p_family_id and v.planet_id = p_planet_id and v.status = 'arrived'
  ) then
    raise exception using errcode = 'SC032', message = 'already_arrived';
  end if;

  select v.planet_id into v_current_planet
  from public.voyages v
  where v.id = v_current_id;

  if v_current_planet is not distinct from p_planet_id then
    -- (9) 今と同じ目的地。航路・残高・台帳は変えない
    v_outcome := 'unchanged';
  else
    -- (10) 航路が無ければ作り、目的地にする。残高は航路へ移さない。前の航路の進捗はそのまま
    insert into public.voyages (family_id, planet_id, progress, required)
    select p_family_id, p.id, 0, p.required_energy
    from public.planets p
    where p.id = p_planet_id
    on conflict (family_id, planet_id) do nothing;

    select v.id into strict v_voyage_id
    from public.voyages v
    where v.family_id = p_family_id and v.planet_id = p_planet_id;

    update public.family_state s
    set current_voyage_id = v_voyage_id, updated_at = now()
    where s.family_id = p_family_id;

    v_outcome := 'updated';
  end if;

  insert into private.destination_requests (client_id, family_id, planet_id, created_by)
  values (p_client_id, p_family_id, p_planet_id, v_caller_id)
  on conflict (client_id) do nothing;

  -- 別の家族が同じ client_id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  return jsonb_build_object('outcome', v_outcome, 'voyage', private.voyage_view(p_family_id));
end;
$$;

-- 目的地を外す（「ここにとどまる」）。判定順は set_destination の (1)〜(4)、目的地なしなら unchanged、あれば updated
create function public.clear_destination(p_family_id uuid, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_caller_id uuid;
  v_current_id uuid;
  v_request private.destination_requests;
  v_outcome text;
begin
  -- (1) 引数
  if p_family_id is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック
  select m.id into v_caller_id
  from public.members m
  where m.family_id = p_family_id
    and m.user_id = (select auth.uid());

  if v_caller_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する
  select s.current_voyage_id into strict v_current_id
  from public.family_state s
  where s.family_id = p_family_id
  for update;

  -- (4) client_id の再送。同じ家族・同じ操作（外す）なら replayed、違えば SC003
  select * into v_request
  from private.destination_requests r
  where r.client_id = p_client_id;

  if found then
    if v_request.family_id = p_family_id and v_request.planet_id is null then
      return jsonb_build_object('outcome', 'replayed', 'voyage', private.voyage_view(p_family_id));
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  if v_current_id is null then
    v_outcome := 'unchanged';
  else
    update public.family_state s
    set current_voyage_id = null, updated_at = now()
    where s.family_id = p_family_id;

    v_outcome := 'updated';
  end if;

  insert into private.destination_requests (client_id, family_id, planet_id, created_by)
  values (p_client_id, p_family_id, null, v_caller_id)
  on conflict (client_id) do nothing;

  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  return jsonb_build_object('outcome', v_outcome, 'voyage', private.voyage_view(p_family_id));
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.voyage_view(uuid) from public, anon, authenticated;

revoke execute on function public.get_voyage(uuid) from public, anon;
revoke execute on function public.set_destination(uuid, text, uuid) from public, anon;
revoke execute on function public.clear_destination(uuid, uuid) from public, anon;

grant execute on function public.get_voyage(uuid) to authenticated;
grant execute on function public.set_destination(uuid, text, uuid) to authenticated;
grant execute on function public.clear_destination(uuid, uuid) to authenticated;
