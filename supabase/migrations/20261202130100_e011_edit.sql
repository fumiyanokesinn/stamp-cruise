-- E-011-be-2: ルーティンの編集 RPC（作成・更新・並び替え・アーカイブ。契約は D-204 (a)(d)、
-- 根拠は D-125・D-140・D-142 (PdM provisional)・D-201 (backend PM)）。
-- 判定順は D-204 (a) の番号どおり。順序を入れ替えない。エラーのときは何も書かない

-- 内部関数 -------------------------------------------------------------------

-- 戻り値の routine（D-204 (a)）。assignee_ids はメンバーの固定順（created_at, id）
create function private.routine_json(p_routine public.routines) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p_routine.id,
    'family_id', p_routine.family_id,
    'title', p_routine.title,
    'icon', p_routine.icon,
    'rule', p_routine.rule,
    'freq', p_routine.freq,
    'time_of_day', p_routine.time_of_day,
    'sort_order', p_routine.sort_order,
    'archived_at', p_routine.archived_at,
    'created_at', p_routine.created_at,
    'assignee_ids', coalesce((
      select jsonb_agg(a.member_id order by m.created_at, m.id)
      from public.routine_assignees a
      join public.members m on m.id = a.member_id
      where a.routine_id = p_routine.id
    ), '[]'::jsonb)
  );
$$;

-- 名前: 前後の空白（半角・全角スペース、タブ、改行）を除いて 1〜20 文字。だめなら SC020 detail title
create function private.clean_routine_title(p_title text) returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_title text := btrim(p_title, E' \t\r\n　');
begin
  if char_length(v_title) not between 1 and 20 then
    raise exception using errcode = 'SC020', message = 'invalid_routine', detail = 'title';
  end if;
  return v_title;
end;
$$;

-- アイコン: SF Symbols 名（D-125）。だめなら SC020 detail icon
create function private.check_routine_icon(p_icon text) returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_icon !~ '^[a-z0-9.]+$' or char_length(p_icon) > 64 then
    raise exception using errcode = 'SC020', message = 'invalid_routine', detail = 'icon';
  end if;
end;
$$;

-- 時間帯: null か "HH:MM"（00:00〜23:59）。だめなら SC022
create function private.check_time_of_day(p_time_of_day text) returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_time_of_day is not null and p_time_of_day !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception using errcode = 'SC022', message = 'invalid_time_of_day', detail = 'time_of_day';
  end if;
end;
$$;

-- 担当者: 空・重複は SC023、この家族のメンバーでない（別家族・存在しない）は 42501。
-- 配列の中の null は呼ぶ側が (1) で 22023 にしている
create function private.check_routine_assignees(p_family_id uuid, p_assignee_ids uuid[]) returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if cardinality(p_assignee_ids) = 0 then
    raise exception using errcode = 'SC023', message = 'invalid_assignees', detail = 'empty';
  end if;
  if (select count(distinct a) from unnest(p_assignee_ids) a) <> cardinality(p_assignee_ids) then
    raise exception using errcode = 'SC023', message = 'invalid_assignees', detail = 'duplicate';
  end if;
  if exists (
    select 1 from unnest(p_assignee_ids) a
    where not exists (select 1 from public.members m where m.id = a and m.family_id = p_family_id)
  ) then
    raise exception using errcode = '42501', message = 'not_family_member', detail = 'assignee_not_in_family';
  end if;
end;
$$;

-- RPC ------------------------------------------------------------------------

create function public.create_routine(
  p_family_id uuid,
  p_client_id uuid,
  p_title text,
  p_icon text,
  p_rule jsonb,
  p_assignee_ids uuid[],
  p_time_of_day text default null
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_rule jsonb;
  v_request jsonb;
  v_existing public.routines;
  v_routine public.routines;
begin
  -- (1) 引数（p_time_of_day だけ null でよい）
  if p_family_id is null or p_client_id is null or p_title is null or p_icon is null
    or p_rule is null or p_assignee_ids is null or array_position(p_assignee_ids, null) is not null then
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

  -- (4) 値の検査: 名前 → アイコン → 規則 → 時間帯
  v_title := private.clean_routine_title(p_title);
  perform private.check_routine_icon(p_icon);
  v_rule := private.normalize_rule(p_rule);
  perform private.check_time_of_day(p_time_of_day);

  -- (5) 担当者
  perform private.check_routine_assignees(p_family_id, p_assignee_ids);

  -- (6) 再送: 最初に送られた内容（整えた後の値。担当者は並べ替えた集合）と比べる。
  -- 後で編集・アーカイブされていても、今の行を返す
  v_request := jsonb_build_object(
    'family_id', p_family_id,
    'title', v_title,
    'icon', p_icon,
    'rule', v_rule,
    'time_of_day', p_time_of_day,
    'assignee_ids', (select jsonb_agg(a order by a) from unnest(p_assignee_ids) a)
  );

  select * into v_existing
  from public.routines r
  where r.client_id = p_client_id;

  if found then
    if v_existing.create_request = v_request then
      return jsonb_build_object('outcome', 'replayed', 'routine', private.routine_json(v_existing));
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  -- (7) 件数上限（終わったやることも数える。アーカイブ済みは数えない）
  if (
    select count(*) from public.routines r
    where r.family_id = p_family_id and r.archived_at is null
  ) >= 50 then
    raise exception using errcode = 'SC024', message = 'routine_limit';
  end if;

  -- (8) 作成。並びは同じ freq の未アーカイブの最後
  insert into public.routines (family_id, title, icon, rule, time_of_day, sort_order, client_id, create_request)
  values (
    p_family_id, v_title, p_icon, v_rule, p_time_of_day,
    coalesce((
      select max(r.sort_order) from public.routines r
      where r.family_id = p_family_id and r.archived_at is null and r.freq = v_rule ->> 'freq'
    ), 0) + 1,
    p_client_id, v_request
  )
  on conflict (client_id) do nothing
  returning * into v_routine;

  -- 別の家族が同じ client_id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  insert into public.routine_assignees (family_id, routine_id, member_id)
  select p_family_id, v_routine.id, a from unnest(p_assignee_ids) a;

  return jsonb_build_object('outcome', 'created', 'routine', private.routine_json(v_routine));
end;
$$;

create function public.update_routine(
  p_routine_id uuid,
  p_title text,
  p_icon text,
  p_rule jsonb,
  p_assignee_ids uuid[],
  p_time_of_day text default null
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_title text;
  v_rule jsonb;
  v_routine public.routines;
  v_current uuid[];
  v_sort_order integer;
begin
  -- (1) 引数（p_time_of_day だけ null でよい。省くと時間帯は消える）
  if p_routine_id is null or p_title is null or p_icon is null or p_rule is null
    or p_assignee_ids is null or array_position(p_assignee_ids, null) is not null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック（ルーティンが無い場合と別家族の場合を区別しない）
  select r.family_id into v_family_id
  from public.routines r
  where r.id = p_routine_id;

  if v_family_id is null or not public.is_family_member(v_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  perform 1
  from public.family_state s
  where s.family_id = v_family_id
  for update;

  select * into strict v_routine
  from public.routines r
  where r.id = p_routine_id;

  -- (4) アーカイブ済み
  if v_routine.archived_at is not null then
    raise exception using errcode = 'SC025', message = 'routine_archived';
  end if;

  -- (5) 値の検査: 名前 → アイコン → 規則 → 時間帯
  v_title := private.clean_routine_title(p_title);
  perform private.check_routine_icon(p_icon);
  v_rule := private.normalize_rule(p_rule);
  perform private.check_time_of_day(p_time_of_day);

  -- (6) 担当者
  perform private.check_routine_assignees(v_family_id, p_assignee_ids);

  -- (7) 今と同じなら unchanged
  select coalesce(array_agg(a.member_id order by a.member_id), '{}') into v_current
  from public.routine_assignees a
  where a.routine_id = p_routine_id;

  if v_routine.title = v_title
    and v_routine.icon = p_icon
    and v_routine.rule = v_rule
    and v_routine.time_of_day is not distinct from p_time_of_day
    and v_current = (select coalesce(array_agg(a order by a), '{}') from unnest(p_assignee_ids) a) then
    return jsonb_build_object('outcome', 'unchanged', 'routine', private.routine_json(v_routine));
  end if;

  -- freq が変わったら新しい freq の最後に並べる。ほかの行の並びは変えない
  v_sort_order := v_routine.sort_order;
  if v_routine.freq <> v_rule ->> 'freq' then
    select coalesce(max(r.sort_order), 0) + 1 into v_sort_order
    from public.routines r
    where r.family_id = v_family_id and r.archived_at is null and r.freq = v_rule ->> 'freq';
  end if;

  update public.routines r
  set title = v_title,
      icon = p_icon,
      rule = v_rule,
      time_of_day = p_time_of_day,
      sort_order = v_sort_order
  where r.id = p_routine_id
  returning * into v_routine;

  -- 担当者は渡した集合にそろえる（過去の押印は stamps に残る）
  delete from public.routine_assignees a
  where a.routine_id = p_routine_id and a.member_id <> all (p_assignee_ids);

  insert into public.routine_assignees (family_id, routine_id, member_id)
  select v_family_id, p_routine_id, a from unnest(p_assignee_ids) a
  on conflict do nothing;

  return jsonb_build_object('outcome', 'updated', 'routine', private.routine_json(v_routine));
end;
$$;

create function public.reorder_routines(
  p_family_id uuid,
  p_freq text,
  p_routine_ids uuid[]
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_current uuid[];
begin
  -- (1) 引数
  if p_family_id is null or p_freq is null or p_routine_ids is null
    or array_position(p_routine_ids, null) is not null then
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

  -- (4) freq
  if p_freq not in ('daily', 'weekly', 'monthly', 'yearly', 'once', 'anytime') then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'freq';
  end if;

  -- (5) この家族に無い id（別家族・存在しない。在るかどうかを教えない）
  if exists (
    select 1 from unnest(p_routine_ids) i
    where not exists (select 1 from public.routines r where r.id = i and r.family_id = p_family_id)
  ) then
    raise exception using errcode = '42501', message = 'not_family_member', detail = 'routine_not_in_family';
  end if;

  -- (6) 今のその freq の未アーカイブと集合が違う・重複あり
  select coalesce(array_agg(r.id order by r.sort_order, r.id), '{}') into v_current
  from public.routines r
  where r.family_id = p_family_id and r.archived_at is null and r.freq = p_freq;

  if (select count(distinct i) from unnest(p_routine_ids) i) <> cardinality(p_routine_ids)
    or cardinality(p_routine_ids) <> cardinality(v_current)
    or exists (select 1 from unnest(p_routine_ids) i where i <> all (v_current)) then
    raise exception using errcode = 'SC026', message = 'stale_order';
  end if;

  -- (7) 今と同じ順なら unchanged。違えば 1 から振り直す
  if p_routine_ids = v_current then
    return jsonb_build_object('outcome', 'unchanged', 'freq', p_freq, 'routine_ids', to_jsonb(p_routine_ids));
  end if;

  update public.routines r
  set sort_order = o.position
  from unnest(p_routine_ids) with ordinality as o(id, position)
  where r.id = o.id;

  return jsonb_build_object('outcome', 'reordered', 'freq', p_freq, 'routine_ids', to_jsonb(p_routine_ids));
end;
$$;

create function public.archive_routine(p_routine_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_routine public.routines;
begin
  -- (1) 引数
  if p_routine_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック（ルーティンが無い場合と別家族の場合を区別しない）
  select r.family_id into v_family_id
  from public.routines r
  where r.id = p_routine_id;

  if v_family_id is null or not public.is_family_member(v_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  perform 1
  from public.family_state s
  where s.family_id = v_family_id
  for update;

  select * into strict v_routine
  from public.routines r
  where r.id = p_routine_id;

  -- (4) アーカイブ済みなら unchanged（archived_at を書き換えない）
  if v_routine.archived_at is not null then
    return jsonb_build_object('outcome', 'unchanged', 'routine', private.routine_json(v_routine));
  end if;

  update public.routines r
  set archived_at = clock_timestamp()
  where r.id = p_routine_id
  returning * into v_routine;

  return jsonb_build_object('outcome', 'archived', 'routine', private.routine_json(v_routine));
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.routine_json(public.routines) from public, anon, authenticated;
revoke execute on function private.clean_routine_title(text) from public, anon, authenticated;
revoke execute on function private.check_routine_icon(text) from public, anon, authenticated;
revoke execute on function private.check_time_of_day(text) from public, anon, authenticated;
revoke execute on function private.check_routine_assignees(uuid, uuid[]) from public, anon, authenticated;

revoke execute on function public.create_routine(uuid, uuid, text, text, jsonb, uuid[], text) from public, anon;
revoke execute on function public.update_routine(uuid, text, text, jsonb, uuid[], text) from public, anon;
revoke execute on function public.reorder_routines(uuid, text, uuid[]) from public, anon;
revoke execute on function public.archive_routine(uuid) from public, anon;

grant execute on function public.create_routine(uuid, uuid, text, text, jsonb, uuid[], text) to authenticated;
grant execute on function public.update_routine(uuid, text, text, jsonb, uuid[], text) to authenticated;
grant execute on function public.reorder_routines(uuid, text, uuid[]) to authenticated;
grant execute on function public.archive_routine(uuid) to authenticated;
