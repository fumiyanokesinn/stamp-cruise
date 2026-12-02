-- E-063-be: くじと探検のバー（explore.md 6.1・6.2）。begin_write に頼らない分。アプリから呼べる関数はここに無い

-- くじの本体。p_a は 0〜99（70 未満ならふつう、95 未満ならレア、それ以外は超レア。数は explore_rules）、p_b は種を選ぶ数
create function private.pick_species(p_planet_id text, p_a integer, p_b integer) returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  v_rules private.explore_rules;
  v_rarity text;
  v_ids text[];
begin
  if p_a is null or p_b is null or p_a not between 0 and 99 or p_b < 0 then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  select * into strict v_rules from private.explore_rules r where r.id;

  v_rarity := case
    when p_a < v_rules.weight_common then 'common'
    when p_a < v_rules.weight_common + v_rules.weight_rare then 'rare'
    else 'super_rare'
  end;

  select array_agg(s.id order by s.number) into v_ids
  from private.species s
  where s.planet_id = p_planet_id and s.rarity = v_rarity;

  if v_ids is null then
    raise exception using errcode = 'SC069', message = 'species_master_missing';
  end if;

  return v_ids[1 + (p_b % array_length(v_ids, 1))];
end;
$$;

-- 探検できる惑星。到着済みの航路のうち、種類のマスタがある最初の惑星。無ければ null
create function private.explore_planet(p_family_id uuid) returns text
language sql
stable
set search_path = ''
as $$
  select v.planet_id
  from public.voyages v
  join public.planets p on p.id = v.planet_id
  where v.family_id = p_family_id
    and v.status = 'arrived'
    and exists (select 1 from private.species s where s.planet_id = v.planet_id)
  order by p.number
  limit 1;
$$;

-- 探検のバーを進める。呼ぶのは voyage の report だけ（家族チェックと family_state の FOR UPDATE は呼ぶ側が済ませる）。
-- 余りは持ちこし、満ちるたびにくじを引いて封をする。戻り値に種類は入れない
create function private.apply_explore(p_family_id uuid, p_amount integer, p_client_id uuid) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_rules private.explore_rules;
  v_planet_id text;
  v_member_id uuid;
  v_step_family uuid;
  v_progress integer;
  v_seq bigint;
  v_bytes bytea;
  v_a bigint;
  v_b bigint;
  v_discovery_id uuid;
  v_new uuid[] := '{}';
begin
  select * into strict v_rules from private.explore_rules r where r.id;

  v_planet_id := private.explore_planet(p_family_id);

  if p_amount is null or p_amount <= 0 then
    select e.progress into v_progress
    from private.explorations e
    where e.family_id = p_family_id and e.planet_id = v_planet_id;
    return jsonb_build_object(
      'added', 0, 'progress', coalesce(v_progress, 0), 'required', v_rules.required,
      'new_discovery_ids', '[]'::jsonb, 'replayed', false);
  end if;

  if p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  if v_planet_id is null then
    raise exception using errcode = 'SC034', message = 'not_arrived';
  end if;

  select m.id into v_member_id
  from public.members m
  where m.family_id = p_family_id
    and m.user_id = (select auth.uid());

  if v_member_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  insert into private.explore_steps (client_id, family_id, planet_id, member_id, amount)
  values (p_client_id, p_family_id, v_planet_id, v_member_id, p_amount)
  on conflict (client_id) do nothing;

  if not found then
    select s.family_id into v_step_family from private.explore_steps s where s.client_id = p_client_id;
    if v_step_family is distinct from p_family_id then
      raise exception using errcode = 'SC003', message = 'client_id_conflict';
    end if;
    select e.progress into v_progress
    from private.explorations e
    where e.family_id = p_family_id and e.planet_id = v_planet_id;
    return jsonb_build_object(
      'added', 0, 'progress', coalesce(v_progress, 0), 'required', v_rules.required,
      'new_discovery_ids', '[]'::jsonb, 'replayed', true);
  end if;

  insert into private.explorations as e (family_id, planet_id, progress)
  values (p_family_id, v_planet_id, p_amount)
  on conflict (family_id, planet_id) do update
    set progress = e.progress + excluded.progress, updated_at = now()
  returning e.progress into v_progress;

  while v_progress >= v_rules.required loop
    v_progress := v_progress - v_rules.required;

    v_bytes := extensions.gen_random_bytes(8);
    v_a := (('x' || encode(substring(v_bytes from 1 for 4), 'hex'))::bit(32)::bigint) % 100;
    v_b := (('x' || encode(substring(v_bytes from 5 for 4), 'hex'))::bit(32)::bigint) & 2147483647;

    select coalesce(max(d.seq), 0) + 1 into v_seq
    from private.discoveries d
    where d.family_id = p_family_id;

    insert into private.discoveries (family_id, planet_id, seq, species_id, cost, found_by, source_client_id)
    values (
      p_family_id, v_planet_id, v_seq,
      private.pick_species(v_planet_id, v_a::integer, v_b::integer),
      v_rules.required, v_member_id, p_client_id)
    returning id into v_discovery_id;

    v_new := v_new || v_discovery_id;
  end loop;

  update private.explorations e
  set progress = v_progress, updated_at = now()
  where e.family_id = p_family_id and e.planet_id = v_planet_id;

  return jsonb_build_object(
    'added', p_amount, 'progress', v_progress, 'required', v_rules.required,
    'new_discovery_ids', to_jsonb(v_new), 'replayed', false);
end;
$$;

revoke execute on function private.pick_species(text, integer, integer) from public, anon, authenticated;
revoke execute on function private.explore_planet(uuid) from public, anon, authenticated;
revoke execute on function private.apply_explore(uuid, integer, uuid) from public, anon, authenticated;
