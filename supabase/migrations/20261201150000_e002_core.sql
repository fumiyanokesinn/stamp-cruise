-- E-002-be: 最小スキーマ・RLS・family_today・stamp RPC（契約は decisions の D-200 / D-202 (backend PM)）

-- API に公開しない内部関数の置き場
create schema private;
revoke all on schema private from public, anon, authenticated;

-- テーブル -------------------------------------------------------------------

create table public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  timezone text not null default 'Asia/Tokyo',
  day_start_hour smallint not null default 4 check (day_start_hour between 0 and 23),
  created_at timestamptz not null default now()
);

create table public.members (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  user_id uuid unique references auth.users (id),
  display_name text not null,
  icon text not null,
  role text not null check (role in ('adult', 'child')),
  created_at timestamptz not null default now(),
  unique (id, family_id),
  constraint members_child_has_no_user check (role <> 'child' or user_id is null)
);

create table public.routines (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  title text not null,
  icon text not null,
  color text,
  frequency text not null default 'daily' check (frequency in ('daily', 'weekly', 'monthly', 'irregular')),
  weekdays smallint[],
  month_days smallint[],
  sort_order integer not null,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  unique (id, family_id)
);

-- 家族内の参照は (id, family_id) の複合外部キーで同じ家族に固定する
create table public.routine_assignees (
  family_id uuid not null references public.families (id) on delete cascade,
  routine_id uuid not null,
  member_id uuid not null,
  primary key (routine_id, member_id),
  foreign key (routine_id, family_id) references public.routines (id, family_id),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

create table public.stamps (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  routine_id uuid not null,
  member_id uuid not null,
  date date not null,
  client_id uuid not null unique,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  unique (routine_id, member_id, date),
  foreign key (routine_id, family_id) references public.routines (id, family_id),
  foreign key (member_id, family_id) references public.members (id, family_id),
  foreign key (created_by, family_id) references public.members (id, family_id)
);

create table public.energy_ledger (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  amount integer not null check (amount <> 0),
  reason text not null,
  ref_id uuid,
  created_at timestamptz not null default now()
);

-- 不変条件: 家族ごとに sum(energy_ledger.amount) = energy_balance
create table public.family_state (
  family_id uuid primary key references public.families (id) on delete cascade,
  energy_balance integer not null default 0 check (energy_balance >= 0),
  updated_at timestamptz not null default now()
);

create index stamps_family_id_date_idx on public.stamps (family_id, date);
create index energy_ledger_family_id_idx on public.energy_ledger (family_id);

-- 内部関数 -------------------------------------------------------------------

create function private.create_family_state() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.family_state (family_id) values (new.id);
  return null;
end;
$$;

create trigger families_create_family_state
after insert on public.families
for each row execute function private.create_family_state();

-- 家族の timezone と day_start_hour から p_at の日付を出す。呼び出し元で家族チェックを済ませること
create function private.family_date(p_family_id uuid, p_at timestamptz) returns date
language sql
stable
set search_path = ''
as $$
  select ((p_at at time zone f.timezone) - make_interval(hours => f.day_start_hour))::date
  from public.families f
  where f.id = p_family_id;
$$;

create function private.stamp_result(
  p_outcome text,
  p_energy_added integer,
  p_energy_balance integer,
  p_stamp public.stamps
) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'outcome', p_outcome,
    'energy_added', p_energy_added,
    'energy_balance', p_energy_balance,
    'stamp', jsonb_build_object(
      'id', p_stamp.id,
      'family_id', p_stamp.family_id,
      'routine_id', p_stamp.routine_id,
      'member_id', p_stamp.member_id,
      'date', p_stamp.date,
      'client_id', p_stamp.client_id,
      'created_by', p_stamp.created_by,
      'created_at', p_stamp.created_at
    )
  );
$$;

-- RPC ------------------------------------------------------------------------

create function public.is_family_member(p_family_id uuid) returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.members m
    where m.family_id = p_family_id
      and m.user_id = (select auth.uid())
  );
$$;

create function public.family_today(p_family_id uuid, p_at timestamptz default now()) returns date
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_family_id is null or p_at is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  if not public.is_family_member(p_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;
  return private.family_date(p_family_id, p_at);
end;
$$;

-- 判定順は D-200 の (1)〜(8)。順序を入れ替えない
create function public.stamp(
  p_routine_id uuid,
  p_member_id uuid,
  p_date date,
  p_client_id uuid
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_caller_id uuid;
  v_balance integer;
  v_archived_at timestamptz;
  v_stamp public.stamps;
begin
  -- (1) 引数
  if p_routine_id is null or p_member_id is null or p_date is null or p_client_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック
  select r.family_id into v_family_id
  from public.routines r
  where r.id = p_routine_id;

  select m.id into v_caller_id
  from public.members m
  where m.family_id = v_family_id
    and m.user_id = (select auth.uid());

  if v_caller_id is null then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (3) 家族ごとに直列化する。以降の読み取りはロック取得後の状態を見る
  select s.energy_balance into strict v_balance
  from public.family_state s
  where s.family_id = v_family_id
  for update;

  -- (4) 再送
  select * into v_stamp
  from public.stamps s
  where s.client_id = p_client_id;

  if found then
    if v_stamp.routine_id = p_routine_id
      and v_stamp.member_id = p_member_id
      and v_stamp.date = p_date then
      return private.stamp_result('replayed', 0, v_balance, v_stamp);
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  -- (5) 今日だけ
  if p_date <> private.family_date(v_family_id, now()) then
    raise exception using errcode = 'SC001', message = 'not_today';
  end if;

  -- (6) 押せる組（detail の順は D-202）
  if not exists (
    select 1 from public.members m
    where m.id = p_member_id and m.family_id = v_family_id
  ) then
    raise exception using errcode = 'SC002', message = 'not_assignable', detail = 'member_not_in_family';
  end if;

  select r.archived_at into v_archived_at
  from public.routines r
  where r.id = p_routine_id;

  if v_archived_at is not null then
    raise exception using errcode = 'SC002', message = 'not_assignable', detail = 'routine_archived';
  end if;

  if not exists (
    select 1 from public.routine_assignees a
    where a.routine_id = p_routine_id and a.member_id = p_member_id
  ) then
    raise exception using errcode = 'SC002', message = 'not_assignable', detail = 'not_assignee';
  end if;

  -- (7) 同じ組の押印済み
  select * into v_stamp
  from public.stamps s
  where s.routine_id = p_routine_id
    and s.member_id = p_member_id
    and s.date = p_date;

  if found then
    return private.stamp_result('duplicate', 0, v_balance, v_stamp);
  end if;

  -- (8) 新規
  insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by)
  values (v_family_id, p_routine_id, p_member_id, p_date, p_client_id, v_caller_id)
  on conflict (client_id) do nothing
  returning * into v_stamp;

  -- 別の家族が同じ client_id を同時に使った場合（家族ロックでは直列化されない）
  if not found then
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  insert into public.energy_ledger (family_id, amount, reason, ref_id)
  values (v_family_id, 1, 'stamp', v_stamp.id);

  update public.family_state s
  set energy_balance = s.energy_balance + 1,
      updated_at = now()
  where s.family_id = v_family_id
  returning s.energy_balance into v_balance;

  return private.stamp_result('created', 1, v_balance, v_stamp);
end;
$$;

-- 権限: 関数 -----------------------------------------------------------------

revoke execute on function private.create_family_state() from public, anon, authenticated;
revoke execute on function private.family_date(uuid, timestamptz) from public, anon, authenticated;
revoke execute on function private.stamp_result(text, integer, integer, public.stamps) from public, anon, authenticated;

revoke execute on function public.is_family_member(uuid) from public, anon;
revoke execute on function public.family_today(uuid, timestamptz) from public, anon;
revoke execute on function public.stamp(uuid, uuid, date, uuid) from public, anon;

grant execute on function public.is_family_member(uuid) to authenticated;
grant execute on function public.family_today(uuid, timestamptz) to authenticated;
grant execute on function public.stamp(uuid, uuid, date, uuid) to authenticated;

-- 権限: テーブル（書き込みは RPC だけ。読み取りは自分の家族だけ） ------------

alter table public.families enable row level security;
alter table public.members enable row level security;
alter table public.routines enable row level security;
alter table public.routine_assignees enable row level security;
alter table public.stamps enable row level security;
alter table public.energy_ledger enable row level security;
alter table public.family_state enable row level security;

revoke insert, update, delete, truncate, references, trigger, maintain on table
  public.families,
  public.members,
  public.routines,
  public.routine_assignees,
  public.stamps,
  public.energy_ledger,
  public.family_state
from anon, authenticated;

grant select on table
  public.families,
  public.members,
  public.routines,
  public.routine_assignees,
  public.stamps,
  public.energy_ledger,
  public.family_state
to anon, authenticated;

create policy families_select_own on public.families
  for select to authenticated using (public.is_family_member(id));
create policy members_select_own on public.members
  for select to authenticated using (public.is_family_member(family_id));
create policy routines_select_own on public.routines
  for select to authenticated using (public.is_family_member(family_id));
create policy routine_assignees_select_own on public.routine_assignees
  for select to authenticated using (public.is_family_member(family_id));
create policy stamps_select_own on public.stamps
  for select to authenticated using (public.is_family_member(family_id));
create policy energy_ledger_select_own on public.energy_ledger
  for select to authenticated using (public.is_family_member(family_id));
create policy family_state_select_own on public.family_state
  for select to authenticated using (public.is_family_member(family_id));
