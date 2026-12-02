-- E-061-be S2: やること・きっかけの書き込み RPC（設計は docs/design/setup.md の 6.3〜6.6・9 章。決定は D-538・D-539）
-- 判定順は設計書の番号どおり。順序を入れ替えない。エラーのときは何も書かない

-- 内部関数 -------------------------------------------------------------------

-- 名前: 前後の空白（半角・全角スペース、タブ、改行）を除いて 1〜20 文字。だめなら SC040 detail title
create function private.clean_cue_title(p_title text) returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_title text := btrim(p_title, E' \t\r\n　');
begin
  if char_length(v_title) not between 1 and 20 then
    raise exception using errcode = 'SC040', message = 'invalid_cue', detail = 'title';
  end if;
  return v_title;
end;
$$;

-- やること -------------------------------------------------------------------

-- p_routine_id はクライアントが作る。その id の行が無ければ作り、あれば直す
create function public.save_routine(
  p_routine_id uuid,
  p_cue_id uuid,
  p_title text,
  p_client_id uuid
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  c_limit constant integer := 50;
  w private.write_context;
  v_title text;
  v_routine public.routines;
begin
  -- (1) 引数
  if p_routine_id is null or p_cue_id is null or p_title is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 名前
  v_title := private.clean_routine_title(p_title);

  -- (3) 家族チェック・ロック・再送
  w := private.begin_write('save_routine', p_client_id, jsonb_build_object(
    'routine_id', p_routine_id, 'cue_id', p_cue_id, 'title', v_title
  ));
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  -- (4) 自分のきっかけか
  if not exists (
    select 1 from public.cues c
    where c.id = p_cue_id and c.member_id = w.member_id
  ) then
    raise exception using errcode = 'SC042', message = 'cue_not_found';
  end if;

  select * into v_routine
  from public.routines r
  where r.id = p_routine_id;

  if found then
    -- (5) 別の家族・相手・前の作りの行（在るかどうかを教えない）
    if v_routine.member_id is distinct from w.member_id then
      raise exception using errcode = 'SC041', message = 'not_owner';
    end if;

    -- (6) 消してある
    if v_routine.archived_at is not null then
      raise exception using errcode = 'SC025', message = 'routine_archived';
    end if;

    update public.routines r
    set title = v_title,
        cue_id = p_cue_id
    where r.id = p_routine_id;
  else
    -- (7) 件数の上限（消したものは数えない）
    if (
      select count(*) from public.routines r
      where r.member_id = w.member_id and r.archived_at is null
    ) >= c_limit then
      raise exception using errcode = 'SC024', message = 'routine_limit';
    end if;

    -- (8) 作成。icon と rule は前の作りの必須の列。くり返しは毎日だけ（D-538 (5)）
    insert into public.routines (id, family_id, member_id, cue_id, title, icon, rule, sort_order)
    values (
      p_routine_id, w.family_id, w.member_id, p_cue_id, v_title, 'circle',
      private.rule_json('daily', 1, null, null, null, null, null, w.today, null, null),
      coalesce((
        select max(r.sort_order) from public.routines r
        where r.member_id = w.member_id and r.archived_at is null
      ), 0) + 1
    )
    on conflict (id) do nothing;

    -- 別の家族が同じ id を同時に使った場合（家族ロックでは直列化されない）
    if not found then
      raise exception using errcode = 'SC041', message = 'not_owner';
    end if;
  end if;

  -- (9)
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

-- 同じ名前で引数がちがう関数を 2 つ置かない（D-539）
drop function public.archive_routine(uuid);

create function public.archive_routine(p_routine_id uuid, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  w private.write_context;
begin
  -- (1) 引数
  if p_routine_id is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック・ロック・再送
  w := private.begin_write('archive_routine', p_client_id, jsonb_build_object('routine_id', p_routine_id));
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  -- (3) 自分のものか（無い場合と区別しない）
  if not exists (
    select 1 from public.routines r
    where r.id = p_routine_id and r.member_id = w.member_id
  ) then
    raise exception using errcode = 'SC041', message = 'not_owner';
  end if;

  -- (4) もう消してあれば書き換えない
  update public.routines r
  set archived_at = clock_timestamp()
  where r.id = p_routine_id and r.archived_at is null;

  -- (5)
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

-- きっかけ -------------------------------------------------------------------

-- p_cue_id はクライアントが作る。作るだけで、今ある行の名前は変えない（D-539 の 1）
create function public.save_cue(p_cue_id uuid, p_title text, p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  c_limit constant integer := 20;
  w private.write_context;
  v_title text;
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
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  -- (3) その id の行がもうある
  if exists (select 1 from public.cues c where c.id = p_cue_id) then
    raise exception using errcode = 'SC041', message = 'not_owner';
  end if;

  -- (4) 同じ名前
  if exists (
    select 1 from public.cues c
    where c.member_id = w.member_id and c.title = v_title
  ) then
    raise exception using errcode = 'SC043', message = 'duplicate_cue';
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
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

create function public.reorder_cues(p_cue_ids uuid[], p_client_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  w private.write_context;
  v_current uuid[];
begin
  -- (1) 引数
  if p_cue_ids is null or p_client_id is null or array_position(p_cue_ids, null) is not null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック・ロック・再送
  w := private.begin_write('reorder_cues', p_client_id, jsonb_build_object('cue_ids', to_jsonb(p_cue_ids)));
  if w.replayed then
    return private.core_state(w.family_id, w.member_id);
  end if;

  -- (3) 自分のきっかけ全部と同じ集まりか（足りない・多い・重複・相手のもの）
  select coalesce(array_agg(c.id order by c.id), '{}') into v_current
  from public.cues c
  where c.member_id = w.member_id;

  if v_current <> (select coalesce(array_agg(i order by i), '{}') from unnest(p_cue_ids) i) then
    raise exception using errcode = 'SC026', message = 'stale_order';
  end if;

  -- (4) 1 から振り直す
  update public.cues c
  set sort_order = o.position
  from unnest(p_cue_ids) with ordinality as o(id, position)
  where c.id = o.id;

  -- (5)
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.clean_cue_title(text) from public, anon, authenticated;

revoke execute on function public.save_routine(uuid, uuid, text, uuid) from public, anon;
revoke execute on function public.archive_routine(uuid, uuid) from public, anon;
revoke execute on function public.save_cue(uuid, text, uuid) from public, anon;
revoke execute on function public.reorder_cues(uuid[], uuid) from public, anon;

grant execute on function public.save_routine(uuid, uuid, text, uuid) to authenticated;
grant execute on function public.archive_routine(uuid, uuid) to authenticated;
grant execute on function public.save_cue(uuid, text, uuid) to authenticated;
grant execute on function public.reorder_cues(uuid[], uuid) to authenticated;

-- 使わなくなった関数は消さず、呼べなくする（戻せるように。D-539）
revoke execute on function public.create_routine(uuid, uuid, text, text, jsonb, uuid[], text) from public, anon, authenticated;
revoke execute on function public.update_routine(uuid, text, text, jsonb, uuid[], text) from public, anon, authenticated;
revoke execute on function public.reorder_routines(uuid, text, uuid[]) from public, anon, authenticated;
revoke execute on function public.get_today(uuid, timestamptz) from public, anon, authenticated;
