-- E-063-be: 探検の状態と「のぞいてみる」（explore.md 6.3・6.4）。土台は 20261202220000_e061_setup_core.sql

-- get_core_state の 3 キー。未開封の行から出すのは、先頭の id と数だけ（種類は出さない）。
-- species_found も、のぞいた分だけ数える。読むだけ。家族チェックは呼ぶ側が済ませる
create or replace function private.core_part_explore(p_family_id uuid) returns jsonb
language sql
stable
set search_path = ''
as $$
  with place as (
    select private.explore_planet(p_family_id) as planet_id
  )
  select jsonb_build_object(
    'exploration', (
      select jsonb_build_object(
        'planet_id', place.planet_id,
        'progress', coalesce(e.progress, 0),
        'required', r.required,
        'remaining', greatest(r.required - coalesce(e.progress, 0), 0),
        'species_total', (
          select count(*) from private.species s where s.planet_id = place.planet_id
        ),
        'species_found', (
          select count(distinct d.species_id)
          from private.discoveries d
          where d.family_id = p_family_id
            and d.planet_id = place.planet_id
            and d.opened_at is not null
        )
      )
      from place
      join private.explore_rules r on r.id
      left join private.explorations e
        on e.family_id = p_family_id and e.planet_id = place.planet_id
      where place.planet_id is not null
    ),
    'discovery', jsonb_build_object(
      'next_id', (
        select d.id
        from private.discoveries d
        where d.family_id = p_family_id and d.opened_at is null
        order by d.seq
        limit 1
      ),
      'waiting_count', (
        select count(*)
        from private.discoveries d
        where d.family_id = p_family_id and d.opened_at is null
      )
    ),
    'aquarium', jsonb_build_object(
      'items', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'discovery_id', o.id,
            'species_id', o.species_id,
            'display_name', s.display_name,
            'description', s.description,
            'rarity', s.rarity,
            'asset', s.asset,
            'nth', o.nth,
            'found_by', o.found_by,
            'opened_by', o.opened_by,
            'opened_at', o.opened_at
          )
          order by o.opened_at, o.seq
        )
        from (
          select d.*, row_number() over (partition by d.species_id order by d.opened_at, d.seq) as nth
          from private.discoveries d
          where d.family_id = p_family_id and d.opened_at is not null
        ) o
        join private.species s on s.id = o.species_id
      ), '[]'::jsonb)
    )
  );
$$;

-- のぞいてみる。返り値は get_core_state と同じ形（のぞいた 1 匹は aquarium.items の discovery_id で探す）
create function public.open_discovery(p_discovery_id uuid, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  w private.write_context;
  v_opened_at timestamptz;
  v_next_id uuid;
begin
  if p_discovery_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  w := private.begin_write('open_discovery', p_client_id, jsonb_build_object('discovery_id', p_discovery_id));

  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  select d.opened_at into v_opened_at
  from private.discoveries d
  where d.id = p_discovery_id and d.family_id = w.family_id;

  -- よその家族の id も、無い id も、同じ答えにする
  if not found then
    raise exception using errcode = 'SC060', message = 'unknown_discovery';
  end if;

  -- 相手が先にのぞいた後。何も変えない
  if v_opened_at is not null then
    return private.core_state(w.family_id, w.member_id);
  end if;

  select d.id into v_next_id
  from private.discoveries d
  where d.family_id = w.family_id and d.opened_at is null
  order by d.seq
  limit 1;

  if v_next_id <> p_discovery_id then
    raise exception using errcode = 'SC061', message = 'not_next_discovery';
  end if;

  update private.discoveries d
  set opened_at = now(), opened_by = w.member_id, open_client_id = p_client_id
  where d.id = p_discovery_id;

  return private.finish_write(w.family_id, w.member_id);
end;
$$;

revoke execute on function private.core_part_explore(uuid) from public, anon, authenticated;
revoke execute on function public.open_discovery(uuid, uuid) from public, anon;
grant execute on function public.open_discovery(uuid, uuid) to authenticated;
