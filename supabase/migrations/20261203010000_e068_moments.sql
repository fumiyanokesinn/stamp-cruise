-- E-068-be: 見せる出来事・並び・既定をサーバーで決める（約束は E-068-be の brief。決定は D-441・D-543・D-545）

-- 出来事（受け取る人ごとに 1 行） ----------------------------------------------

-- seen_at が null = まだ見せていない。作るのは report だけ。seq は古い順のため（同じ報告の行は created_at が同じになる）
create table private.moments (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  family_id uuid not null references public.families (id) on delete cascade,
  member_id uuid not null,
  kind text not null check (kind in ('arrived', 'all_reported', 'discovery')),
  date date not null,
  voyage_id uuid,
  discovery_id uuid references private.discoveries (id) on delete cascade,
  created_at timestamptz not null default now(),
  seen_at timestamptz,
  foreign key (member_id, family_id) references public.members (id, family_id),
  foreign key (voyage_id, family_id) references public.voyages (id, family_id) on delete cascade,
  constraint moments_kind_columns check (
    (kind = 'arrived') = (voyage_id is not null) and (kind = 'discovery') = (discovery_id is not null)
  )
);

create unique index moments_arrived_key on private.moments (voyage_id, member_id) where kind = 'arrived';
create unique index moments_all_reported_key on private.moments (member_id, date) where kind = 'all_reported';
create unique index moments_discovery_key on private.moments (discovery_id, member_id) where kind = 'discovery';
create index moments_unseen_idx on private.moments (member_id, seq) where seen_at is null;

alter table private.moments enable row level security;
revoke all on table private.moments from public, anon, authenticated;

-- 自分にまだ見せていない出来事。全部報告は今日の分だけ、発見はのぞく前だけ。家族チェックは呼ぶ側が済ませる
create function private.core_moments(p_member_id uuid, p_today date) returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', m.id, 'kind', m.kind, 'date', m.date,
      'voyage_id', m.voyage_id, 'discovery_id', m.discovery_id
    )
    order by m.seq
  ), '[]'::jsonb)
  from private.moments m
  left join private.discoveries d on d.id = m.discovery_id
  where m.member_id = p_member_id
    and m.seen_at is null
    and (m.kind <> 'all_reported' or m.date = p_today)
    and (m.kind <> 'discovery' or d.opened_at is null);
$$;

revoke execute on function private.core_moments(uuid, date) from public, anon, authenticated;

-- 自分の出来事を見たことにする
create function public.ack_moment(p_moment_id uuid, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  w private.write_context;
  v_seen_at timestamptz;
begin
  if p_moment_id is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  w := private.begin_write('ack_moment', p_client_id, jsonb_build_object('moment_id', p_moment_id));
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  select m.seen_at into v_seen_at
  from private.moments m
  where m.id = p_moment_id and m.member_id = w.member_id;

  -- 無い・相手・別の家族を区別しない
  if not found then
    raise exception using errcode = 'SC050', message = 'moment_not_found';
  end if;

  -- もう見たもの。何も変えない
  if v_seen_at is not null then
    return private.core_state(w.family_id, w.member_id);
  end if;

  update private.moments m set seen_at = now() where m.id = p_moment_id;

  return private.finish_write(w.family_id, w.member_id);
end;
$$;

revoke execute on function public.ack_moment(uuid, uuid) from public, anon;
grant execute on function public.ack_moment(uuid, uuid) to authenticated;

-- 読む ------------------------------------------------------------------------

-- 20261202220000 の置き換え。足したのは routine_form・moments と、やることをきっかけの順に並べること
create or replace function private.core_state(p_family_id uuid, p_member_id uuid) returns jsonb
language sql
stable
set search_path = ''
as $$
  with d as (
    select private.family_date(f.id, now()) as today, f.timezone, f.day_start_hour
    from public.families f
    where f.id = p_family_id
  )
  select jsonb_build_object(
    'version', (select s.version from public.family_signals s where s.family_id = p_family_id),
    'today', d.today,
    'next_day_start',
      ((d.today + 1)::timestamp + make_interval(hours => d.day_start_hour)) at time zone d.timezone,
    'me', p_member_id,
    'members', coalesce((
      select jsonb_agg(
        jsonb_build_object('id', m.id, 'display_name', m.display_name)
        order by m.created_at, m.id
      )
      from public.members m
      where m.family_id = p_family_id and m.role = 'adult'
    ), '[]'::jsonb),
    'cues', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', c.id, 'member_id', c.member_id, 'title', c.title,
          'standard_key', c.standard_key, 'sort_order', c.sort_order
        )
        order by c.member_id, c.sort_order, c.id
      )
      from public.cues c
      where c.family_id = p_family_id
    ), '[]'::jsonb),
    'routines', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', r.id, 'member_id', r.member_id, 'cue_id', r.cue_id,
          'title', r.title, 'sort_order', r.sort_order
        )
        order by r.member_id, c.sort_order, c.id, r.sort_order, r.id
      )
      from public.routines r
      join public.cues c on c.id = r.cue_id
      where r.family_id = p_family_id and r.member_id is not null and r.archived_at is null
    ), '[]'::jsonb),
    'routine_form', jsonb_build_object(
      'default_cue_id', (
        select c.id
        from public.cues c
        where c.member_id = p_member_id
        order by (c.standard_key is not distinct from 'breakfast') desc, c.sort_order, c.id
        limit 1
      ),
      'suggestions', jsonb_build_array('歯みがき', '水を飲む', 'ストレッチ', '絵本を読む')
    ),
    'moments', private.core_moments(p_member_id, d.today)
  )
  || private.core_part_voyage(p_family_id, d.today)
  || private.core_part_explore(p_family_id)
  from d;
$$;

-- 20261202230620 の置き換え。足したのは aquarium.groups。並びはふつう → レア → 超レア、泳ぐのは新しい 3 匹（D-539）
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
      ), '[]'::jsonb),
      'groups', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'species_id', g.species_id,
            'display_name', s.display_name,
            'rarity', s.rarity,
            'count', g.total,
            'hidden_count', g.total - cardinality(g.swimming),
            'swimming', to_jsonb(g.swimming)
          )
          order by array_position(array['common', 'rare', 'super_rare'], s.rarity), g.species_id collate "C"
        )
        from (
          select o.species_id, count(*)::integer as total,
            array_agg(o.id order by o.opened_at, o.seq) filter (where o.newest <= 3) as swimming
          from (
            select d.*,
              row_number() over (partition by d.species_id order by d.opened_at desc, d.seq desc) as newest
            from private.discoveries d
            where d.family_id = p_family_id and d.opened_at is not null
          ) o
          group by o.species_id
        ) g
        join private.species s on s.id = g.species_id
      ), '[]'::jsonb)
    )
  );
$$;

-- 書く ------------------------------------------------------------------------

-- 20261203000100 の置き換え。足したのは (8) の後の出来事の記録
create or replace function public.report(
  p_routine_id uuid,
  p_date date,
  p_outcome text,
  p_client_id uuid
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  w private.write_context;
  v_rule record;
  v_routine public.routines;
  v_before public.reports;
  v_credited integer;
  v_n integer;
  v_voyage_id uuid;
  v_status text;
  v_arrived boolean := false;
begin
  -- (1) 引数
  if p_routine_id is null or p_date is null or p_outcome is null or p_client_id is null
    or p_outcome not in ('done', 'not_done', 'pending') then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック・ロック・再送
  w := private.begin_write('report', p_client_id, jsonb_build_object(
    'routine_id', p_routine_id, 'date', to_char(p_date, 'YYYY-MM-DD'), 'outcome', p_outcome
  ));

  -- (3) 再送は何も書かない
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  -- (4) 今日だけ
  if p_date <> w.today then
    raise exception using errcode = 'SC001', message = 'not_today';
  end if;

  -- (5) 自分のやることか（無い・別の家族・相手・前の作りの行を区別しない）
  select * into v_routine
  from public.routines r
  where r.id = p_routine_id and r.family_id = w.family_id;

  if v_routine.member_id is distinct from w.member_id then
    raise exception using errcode = 'SC041', message = 'not_owner';
  end if;

  -- (6) 消してある
  if v_routine.archived_at is not null then
    raise exception using errcode = 'SC025', message = 'routine_archived';
  end if;

  -- (7) 進む量 n。まだ進めていない差だけ。マイナスにならないので、取り消してもバーは戻らない
  select * into v_rule from private.report_rule();

  select * into v_before
  from public.reports r
  where r.routine_id = p_routine_id and r.member_id = w.member_id and r.date = p_date;

  v_credited := coalesce(v_before.credited, 0);
  v_n := greatest(0, least(
    case p_outcome when 'done' then v_rule.done when 'not_done' then v_rule.not_done else v_rule.pending end,
    v_rule.daily_limit
  ) - v_credited);

  insert into public.reports as r (family_id, routine_id, member_id, date, outcome, credited)
  values (w.family_id, p_routine_id, w.member_id, p_date, p_outcome, v_n)
  on conflict (routine_id, member_id, date) do update
    set outcome = excluded.outcome,
        credited = r.credited + excluded.credited,
        updated_at = now();

  -- (8) 航行が無い家族は、最初の航行を作ってから進める（家族の鍵を持っているので、2 人同時でも 1 つ）
  if v_n >= 1 then
    if exists (
      select 1 from public.family_state s
      where s.family_id = w.family_id and s.current_voyage_id is null
    ) then
      perform private.start_first_voyage(w.family_id);
    end if;

    select v.id, v.status into v_voyage_id, v_status
    from public.family_state s
    join public.voyages v on v.id = s.current_voyage_id and v.family_id = s.family_id
    where s.family_id = w.family_id;

    perform private.advance_progress(w.family_id, v_n, p_client_id);

    v_arrived := v_status = 'traveling' and exists (
      select 1 from public.voyages v where v.id = v_voyage_id and v.status = 'arrived'
    );
  end if;

  -- 出来事: 到着（大人 2 人へ）
  if v_arrived then
    insert into private.moments (family_id, member_id, kind, date, voyage_id)
    select w.family_id, m.id, 'arrived', w.today, v_voyage_id
    from public.members m
    where m.family_id = w.family_id and m.role = 'adult'
    on conflict do nothing;
  end if;

  -- 出来事: 全部報告（本人へ）。この報告で「まだ」が無くなったとき。同じ報告で着いたときは、見たことにして済ませる（D-543）
  if p_outcome <> 'pending' and coalesce(v_before.outcome, 'pending') = 'pending'
    and not exists (
      select 1 from public.routines t
      where t.member_id = w.member_id and t.archived_at is null
        and not exists (
          select 1 from public.reports r
          where r.routine_id = t.id and r.member_id = w.member_id and r.date = w.today
            and r.outcome <> 'pending'
        )
    ) then
    insert into private.moments (family_id, member_id, kind, date, seen_at)
    values (w.family_id, w.member_id, 'all_reported', w.today, case when v_arrived then now() end)
    on conflict do nothing;
  end if;

  -- 出来事: 発見（報告した本人へ）
  insert into private.moments (family_id, member_id, kind, date, discovery_id)
  select w.family_id, w.member_id, 'discovery', w.today, d.id
  from private.discoveries d
  where d.family_id = w.family_id and d.source_client_id = p_client_id
  order by d.seq
  on conflict do nothing;

  -- (9)
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

-- 20261202220100 の置き換え。本人の同じ名前はエラーにせず、あるものを使う。返り値に selected_cue_id を足す
create or replace function public.save_cue(p_cue_id uuid, p_title text, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  c_limit constant integer := 20;
  w private.write_context;
  v_title text;
  v_selected_id uuid;
  v_last public.cues;
  v_sort_order integer;
begin
  -- (1) 引数・名前
  if p_cue_id is null or p_title is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  v_title := private.clean_cue_title(p_title);

  -- (2) 家族チェック・ロック・再送
  w := private.begin_write('save_cue', p_client_id, jsonb_build_object(
    'cue_id', p_cue_id, 'title', v_title
  ));

  -- (3) 本人の同じ名前があれば、それを使う（再送もここで同じ id になる。名前は変わらず、きっかけは消えない）
  select c.id into v_selected_id
  from public.cues c
  where c.member_id = w.member_id and c.title = v_title;

  if w.replayed or v_selected_id is not null then
    return private.core_state(w.family_id, w.member_id)
      || jsonb_build_object('selected_cue_id', v_selected_id);
  end if;

  -- (4) その id の行がもうある
  if exists (select 1 from public.cues c where c.id = p_cue_id) then
    raise exception using errcode = 'SC041', message = 'not_owner';
  end if;

  -- (5) 個数の上限（標準も数える）
  if (select count(*) from public.cues c where c.member_id = w.member_id) >= c_limit then
    raise exception using errcode = 'SC044', message = 'cue_limit';
  end if;

  -- (6) 「いつでも」が一番下にあれば、そのすぐ上。そうでなければ一番下
  select * into v_last
  from public.cues c
  where c.member_id = w.member_id
  order by c.sort_order desc
  limit 1;

  if v_last.standard_key = 'anytime' then
    v_sort_order := v_last.sort_order;
    update public.cues c
    set sort_order = c.sort_order + 1
    where c.id = v_last.id;
  else
    v_sort_order := coalesce(v_last.sort_order, 0) + 1;
  end if;

  insert into public.cues (id, family_id, member_id, title, sort_order)
  values (p_cue_id, w.family_id, w.member_id, v_title, v_sort_order)
  on conflict (id) do nothing;

  -- 別の家族が同じ id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC041', message = 'not_owner';
  end if;

  -- (7)
  return private.finish_write(w.family_id, w.member_id)
    || jsonb_build_object('selected_cue_id', p_cue_id);
end;
$$;
