-- E-061-be S1: 登録と共有の土台（設計は docs/design/setup.md の 5 章・6.1・6.2。決定は D-538・D-539）
-- 書き込み RPC は private.begin_write で始め、private.finish_write で終える。返り値は get_core_state と同じ形

-- きっかけ -------------------------------------------------------------------

-- sort_order は並べ替えの途中で重なるので、一意にしない
create table public.cues (
  id uuid primary key,
  family_id uuid not null references public.families (id) on delete cascade,
  member_id uuid not null,
  title text not null check (char_length(title) between 1 and 20),
  standard_key text check (standard_key in ('wake', 'breakfast', 'home', 'bath', 'anytime')),
  sort_order integer not null,
  created_at timestamptz not null default now(),
  unique (id, family_id),
  unique (member_id, title),
  unique (member_id, standard_key),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

-- 標準のきっかけ 5 つ。呼ぶのは「大人ができたときのトリガー」と「今いる大人への 1 回」だけ
create function private.add_standard_cues(p_family_id uuid, p_member_id uuid) returns void
language sql
volatile
set search_path = ''
as $$
  insert into public.cues (id, family_id, member_id, title, standard_key, sort_order)
  select gen_random_uuid(), p_family_id, p_member_id, s.title, s.standard_key, s.sort_order
  from (values
    ('起きたあと', 'wake', 1),
    ('朝ごはんのあと', 'breakfast', 2),
    ('帰ってきたあと', 'home', 3),
    ('お風呂のあと', 'bath', 4),
    ('いつでも', 'anytime', 5)
  ) as s (title, standard_key, sort_order);
$$;

create function private.members_add_standard_cues() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.add_standard_cues(new.family_id, new.id);
  return null;
end;
$$;

create trigger members_add_standard_cues
after insert on public.members
for each row when (new.role = 'adult')
execute function private.members_add_standard_cues();

select private.add_standard_cues(m.family_id, m.id)
from public.members m
where m.role = 'adult';

-- やること -------------------------------------------------------------------

-- 2 列とも null なのは、前の作りの行だけ（get_core_state に出さない。D-539 の 4）
alter table public.routines
  add column member_id uuid,
  add column cue_id uuid,
  add constraint routines_member_and_cue_check check ((member_id is null) = (cue_id is null)),
  add constraint routines_member_fkey
    foreign key (member_id, family_id) references public.members (id, family_id),
  add constraint routines_cue_fkey
    foreign key (cue_id, family_id) references public.cues (id, family_id);

-- 合図と version -------------------------------------------------------------

create table public.family_signals (
  family_id uuid primary key references public.families (id) on delete cascade,
  version bigint not null default 0,
  updated_at timestamptz not null default now()
);

create function private.create_family_signal() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.family_signals (family_id) values (new.id);
  return null;
end;
$$;

create trigger families_create_family_signal
after insert on public.families
for each row execute function private.create_family_signal();

insert into public.family_signals (family_id)
select f.id from public.families f;

-- Realtime に流すのはこの表だけ。行に家族と version しか無いので、合図から中身は分からない
alter publication supabase_realtime add table public.family_signals;

-- 送り直しの記録 -------------------------------------------------------------

create table private.client_requests (
  client_id uuid primary key,
  family_id uuid not null references public.families (id) on delete cascade,
  member_id uuid not null,
  rpc text not null,
  request jsonb not null,
  created_at timestamptz not null default now(),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

-- 読む -----------------------------------------------------------------------

-- 仮の関数。中身は voyage が create or replace で入れる（引数の名前は変えない）
create function private.core_part_voyage(p_family_id uuid, p_today date) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'reports', jsonb_build_object('date', p_today, 'items', '[]'::jsonb),
    'voyage', null
  );
$$;

-- 仮の関数。中身は explore が create or replace で入れる（引数の名前は変えない）
create function private.core_part_explore(p_family_id uuid) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'exploration', null,
    'discovery', jsonb_build_object('next_id', null, 'waiting_count', 0),
    'aquarium', jsonb_build_object('items', '[]'::jsonb)
  );
$$;

-- 呼び出し元で家族チェックを済ませること
create function private.core_state(p_family_id uuid, p_member_id uuid) returns jsonb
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
        order by c.member_id, c.sort_order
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
        order by r.member_id, r.sort_order, r.id
      )
      from public.routines r
      where r.family_id = p_family_id and r.member_id is not null and r.archived_at is null
    ), '[]'::jsonb)
  )
  || private.core_part_voyage(p_family_id, d.today)
  || private.core_part_explore(p_family_id)
  from d;
$$;

create function public.get_core_state() returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_member_id uuid;
begin
  select m.family_id, m.id into v_family_id, v_member_id
  from public.members m
  where m.user_id = (select auth.uid());

  if v_member_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  return private.core_state(v_family_id, v_member_id);
end;
$$;

-- 書く RPC の共通の始めと終わり ----------------------------------------------

create type private.write_context as (
  family_id uuid,
  member_id uuid,
  today date,
  replayed boolean
);

-- 家族チェック → 家族ごとのロック → 送り直しの確認。replayed が true なら、呼び手は何も書かずに
-- private.core_state を返す
create function private.begin_write(p_rpc text, p_client_id uuid, p_request jsonb)
returns private.write_context
language plpgsql
volatile
set search_path = ''
as $$
declare
  w private.write_context;
  v_existing private.client_requests;
begin
  if p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  select m.family_id, m.id into w.family_id, w.member_id
  from public.members m
  where m.user_id = (select auth.uid());

  if w.member_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  perform 1
  from public.family_state s
  where s.family_id = w.family_id
  for update;

  w.today := private.family_date(w.family_id, now());

  select * into v_existing
  from private.client_requests q
  where q.client_id = p_client_id;

  if found then
    if v_existing.family_id = w.family_id
      and v_existing.rpc = p_rpc
      and v_existing.request = p_request then
      w.replayed := true;
      return w;
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  insert into private.client_requests (client_id, family_id, member_id, rpc, request)
  values (p_client_id, w.family_id, w.member_id, p_rpc, p_request)
  on conflict (client_id) do nothing;

  -- 別の家族が同じ client_id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  w.replayed := false;
  return w;
end;
$$;

-- version を進める（これが相手への合図になる）。最新の状態を返す
create function private.finish_write(p_family_id uuid, p_member_id uuid) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
begin
  update public.family_signals s
  set version = s.version + 1,
      updated_at = clock_timestamp()
  where s.family_id = p_family_id;

  return private.core_state(p_family_id, p_member_id);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.add_standard_cues(uuid, uuid) from public, anon, authenticated;
revoke execute on function private.members_add_standard_cues() from public, anon, authenticated;
revoke execute on function private.create_family_signal() from public, anon, authenticated;
revoke execute on function private.core_part_voyage(uuid, date) from public, anon, authenticated;
revoke execute on function private.core_part_explore(uuid) from public, anon, authenticated;
revoke execute on function private.core_state(uuid, uuid) from public, anon, authenticated;
revoke execute on function private.begin_write(text, uuid, jsonb) from public, anon, authenticated;
revoke execute on function private.finish_write(uuid, uuid) from public, anon, authenticated;

revoke execute on function public.get_core_state() from public, anon;
grant execute on function public.get_core_state() to authenticated;

alter table public.cues enable row level security;
alter table public.family_signals enable row level security;

-- cues は API から読めない・書けない。読むのは get_core_state、書くのは RPC だけ
revoke all on table public.cues from anon, authenticated;
revoke all on table private.client_requests from public, anon, authenticated;

-- Realtime が、見てよい人にだけ合図を送るための select
revoke all on table public.family_signals from anon, authenticated;
grant select on table public.family_signals to authenticated;

create policy family_signals_select_own on public.family_signals
  for select to authenticated using (public.is_family_member(family_id));
