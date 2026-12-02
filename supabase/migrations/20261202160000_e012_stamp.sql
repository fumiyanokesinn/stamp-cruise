-- E-012-be-1: 全達成ボーナスの表・内部の関数・stamp の置き換え（契約は D-207 (backend PM)、額は D-506・D-507）
-- 数はすべて台帳（energy_ledger）から出す。同じ数をほかの列に持たない

-- テーブル -------------------------------------------------------------------

-- 個人（member）・家族（family）の全達成。取り消しても行は消さず canceled_at を入れる（付け直しは null に戻す）
create table public.daily_bonuses (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  member_id uuid,
  date date not null,
  kind text not null check (kind in ('member', 'family')),
  created_at timestamptz not null default now(),
  canceled_at timestamptz,
  constraint daily_bonuses_kind_member check (
    (kind = 'member' and member_id is not null) or (kind = 'family' and member_id is null)
  ),
  constraint daily_bonuses_unique unique nulls not distinct (family_id, member_id, date, kind),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

-- 取り消した押印の記録（API から見えない）。stamp_id は stamps の行が消えるので外部キーにしない。
-- client_id は unique にしない（別の家族が同じ client_id を使っても取消が止まらないように）
create table private.stamp_cancellations (
  stamp_id uuid primary key,
  family_id uuid not null references public.families (id) on delete cascade,
  routine_id uuid not null,
  member_id uuid not null,
  date date not null,
  client_id uuid not null,
  created_by uuid not null,
  stamped_at timestamptz not null,
  energy_removed integer not null check (energy_removed >= 0),
  revoked_bonuses jsonb not null default '[]'::jsonb,
  canceled_by uuid not null,
  canceled_at timestamptz not null default now(),
  foreign key (routine_id, family_id) references public.routines (id, family_id),
  foreign key (member_id, family_id) references public.members (id, family_id),
  foreign key (created_by, family_id) references public.members (id, family_id),
  foreign key (canceled_by, family_id) references public.members (id, family_id)
);

create index stamp_cancellations_client_id_idx on private.stamp_cancellations (client_id);
create index stamp_cancellations_group_idx on private.stamp_cancellations (family_id, routine_id, member_id, date);
create index stamp_cancellations_family_date_idx on private.stamp_cancellations (family_id, date);
create index daily_bonuses_family_date_idx on public.daily_bonuses (family_id, date);
create index energy_ledger_ref_id_idx on public.energy_ledger (ref_id);

-- 内部の関数 -----------------------------------------------------------------

-- 台帳の ref_id と reason の合計
create function private.ledger_total(p_ref_id uuid, p_reasons text[]) returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(l.amount), 0)::integer
  from public.energy_ledger l
  where l.ref_id = p_ref_id and l.reason = any (p_reasons);
$$;

-- 台帳に書いて残高を動かし、処理後の残高を返す。額が 0 なら何も書かない
create function private.post_energy(p_family_id uuid, p_amount integer, p_reason text, p_ref_id uuid) returns integer
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_balance integer;
begin
  if p_amount <> 0 then
    insert into public.energy_ledger (family_id, amount, reason, ref_id)
    values (p_family_id, p_amount, p_reason, p_ref_id);

    update public.family_state s
    set energy_balance = s.energy_balance + p_amount,
        updated_at = now()
    where s.family_id = p_family_id
    returning s.energy_balance into v_balance;
  else
    select s.energy_balance into v_balance
    from public.family_state s
    where s.family_id = p_family_id;
  end if;
  return v_balance;
end;
$$;

-- 押印の額（D-207 (d)）。押印の行を入れた後に呼ぶ（数 1 は今押した分を含む）
--  (1) 同じ組・同じ日の取り消した押印に、引けずに残った分がある → 0
--  (2) 今日作ったやること → 数 1 > 数 2 なら 1、でなければ 0
--  (3) それ以外 → 1
create function private.stamp_amount(p_family_id uuid, p_routine_id uuid, p_member_id uuid, p_date date) returns integer
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_created_at timestamptz;
  v_count1 integer;
  v_count2 integer;
begin
  if exists (
    select 1
    from private.stamp_cancellations c
    where c.family_id = p_family_id
      and c.routine_id = p_routine_id
      and c.member_id = p_member_id
      and c.date = p_date
      and private.ledger_total(c.stamp_id, array['stamp', 'unstamp']) > 0
  ) then
    return 0;
  end if;

  select r.created_at into v_created_at from public.routines r where r.id = p_routine_id;

  if private.family_date(p_family_id, v_created_at) <> p_date then
    return 1;
  end if;

  -- 数 1: 今日作った、アーカイブしていないやることの、今日の押印の数（家族の合計）
  select count(*) into v_count1
  from public.stamps s
  join public.routines r on r.id = s.routine_id and r.family_id = s.family_id
  where s.family_id = p_family_id
    and s.date = p_date
    and r.archived_at is null
    and private.family_date(p_family_id, r.created_at) = p_date;

  -- 数 2: 今日作ったやること（アーカイブ済みも含む）の今日の押印でもらっている額（stamps と取消の記録の両方）
  select coalesce(sum(l.amount), 0)::integer into v_count2
  from public.energy_ledger l
  where l.family_id = p_family_id
    and l.reason in ('stamp', 'unstamp')
    and l.ref_id in (
      select s.id
      from public.stamps s
      join public.routines r on r.id = s.routine_id and r.family_id = s.family_id
      where s.family_id = p_family_id and s.date = p_date
        and private.family_date(p_family_id, r.created_at) = p_date
      union all
      select c.stamp_id
      from private.stamp_cancellations c
      join public.routines r on r.id = c.routine_id and r.family_id = c.family_id
      where c.family_id = p_family_id and c.date = p_date
        and private.family_date(p_family_id, r.created_at) = p_date
    );

  return case when v_count1 > v_count2 then 1 else 0 end;
end;
$$;

-- 個人の全達成: 今日の予定の組（アーカイブしていない・今の担当者・anytime でない・予定の日）が 1 つ以上あり全部押印済み
create function private.member_all_done(p_family_id uuid, p_member_id uuid, p_date date) returns boolean
language sql
volatile
set search_path = ''
as $$
  select coalesce(count(*) > 0 and count(*) = count(st.id), false)
  from public.routine_assignees ra
  join public.routines r on r.id = ra.routine_id and r.family_id = ra.family_id
  left join public.stamps st
    on st.routine_id = ra.routine_id and st.member_id = ra.member_id and st.date = p_date
  where ra.family_id = p_family_id
    and ra.member_id = p_member_id
    and r.archived_at is null
    and r.freq <> 'anytime'
    and private.is_scheduled(r.rule, p_date);
$$;

-- 家族の全達成: 今日の予定の組がある人が 1 人以上いて、その全員が個人の全達成
create function private.family_all_done(p_family_id uuid, p_date date) returns boolean
language sql
volatile
set search_path = ''
as $$
  select coalesce(count(*) > 0 and bool_and(t.total = t.done), false)
  from (
    select ra.member_id, count(*) as total, count(st.id) as done
    from public.routine_assignees ra
    join public.routines r on r.id = ra.routine_id and r.family_id = ra.family_id
    left join public.stamps st
      on st.routine_id = ra.routine_id and st.member_id = ra.member_id and st.date = p_date
    where ra.family_id = p_family_id
      and r.archived_at is null
      and r.freq <> 'anytime'
      and private.is_scheduled(r.rule, p_date)
    group by ra.member_id
  ) t;
$$;

-- ボーナス 1 つを付ける（個人 1・家族 2 から、その行の引けずに残った分を引く）。すでに付いていれば null
create function private.grant_bonus(p_family_id uuid, p_member_id uuid, p_date date, p_kind text) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_reason text := 'bonus_' || p_kind;
  v_full integer := case p_kind when 'member' then 1 else 2 end;
  v_row public.daily_bonuses;
  v_add integer;
begin
  select * into v_row
  from public.daily_bonuses b
  where b.family_id = p_family_id
    and b.member_id is not distinct from p_member_id
    and b.date = p_date
    and b.kind = p_kind;

  if found and v_row.canceled_at is null then
    return null;
  end if;

  if not found then
    insert into public.daily_bonuses (family_id, member_id, date, kind)
    values (p_family_id, p_member_id, p_date, p_kind)
    returning * into v_row;
  else
    update public.daily_bonuses b set canceled_at = null where b.id = v_row.id;
  end if;

  v_add := greatest(v_full - private.ledger_total(v_row.id, array[v_reason, v_reason || '_cancel']), 0);
  perform private.post_energy(p_family_id, v_add, v_reason, v_row.id);

  return jsonb_build_object('kind', p_kind, 'member_id', p_member_id, 'energy_added', v_add);
end;
$$;

-- 押印（created）のあとに呼ぶ。付けるだけ。個人は押された人だけを見る。戻り値は member → family の順
create function private.grant_bonuses(p_family_id uuid, p_member_id uuid, p_date date) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_result jsonb := '[]'::jsonb;
  v_bonus jsonb;
begin
  if private.member_all_done(p_family_id, p_member_id, p_date) then
    v_bonus := private.grant_bonus(p_family_id, p_member_id, p_date, 'member');
    if v_bonus is not null then
      v_result := v_result || jsonb_build_array(v_bonus);
    end if;
  end if;

  if private.family_all_done(p_family_id, p_date) then
    v_bonus := private.grant_bonus(p_family_id, null, p_date, 'family');
    if v_bonus is not null then
      v_result := v_result || jsonb_build_array(v_bonus);
    end if;
  end if;

  return v_result;
end;
$$;

-- 付いているボーナス 1 つを取り消す。残高で足りる分だけ引く（0 未満にしない）。付いていなければ null
create function private.revoke_bonus(p_family_id uuid, p_member_id uuid, p_date date, p_kind text) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_reason text := 'bonus_' || p_kind;
  v_row public.daily_bonuses;
  v_balance integer;
  v_removed integer;
begin
  select * into v_row
  from public.daily_bonuses b
  where b.family_id = p_family_id
    and b.member_id is not distinct from p_member_id
    and b.date = p_date
    and b.kind = p_kind
    and b.canceled_at is null;

  if not found then
    return null;
  end if;

  select s.energy_balance into v_balance from public.family_state s where s.family_id = p_family_id;
  v_removed := greatest(least(private.ledger_total(v_row.id, array[v_reason, v_reason || '_cancel']), v_balance), 0);

  update public.daily_bonuses b set canceled_at = now() where b.id = v_row.id;
  perform private.post_energy(p_family_id, -v_removed, v_reason || '_cancel', v_row.id);

  return jsonb_build_object('kind', p_kind, 'member_id', p_member_id, 'energy_removed', v_removed);
end;
$$;

-- 取消（押印の行を消した後）に呼ぶ。取り消すだけ。個人は取り消された押印の担当者だけを見る。戻り値は member → family の順
create function private.revoke_bonuses(p_family_id uuid, p_member_id uuid, p_date date) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_result jsonb := '[]'::jsonb;
  v_bonus jsonb;
begin
  if not private.member_all_done(p_family_id, p_member_id, p_date) then
    v_bonus := private.revoke_bonus(p_family_id, p_member_id, p_date, 'member');
    if v_bonus is not null then
      v_result := v_result || jsonb_build_array(v_bonus);
    end if;
  end if;

  if not private.family_all_done(p_family_id, p_date) then
    v_bonus := private.revoke_bonus(p_family_id, null, p_date, 'family');
    if v_bonus is not null then
      v_result := v_result || jsonb_build_array(v_bonus);
    end if;
  end if;

  return v_result;
end;
$$;

-- stamp の置き換え -----------------------------------------------------------

-- 判定順は D-200 の (1)〜(8)。足すのは canceled（(4)）と not_scheduled（(6) の最後）だけ。順序を入れ替えない
create or replace function public.stamp(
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
  v_rule jsonb;
  v_hit record;
  v_stamp public.stamps;
  v_amount integer;
  v_bonuses jsonb;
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

  -- (4) 再送。stamps と取消の記録を 1 つの SQL 文で一緒に調べる（2 文に分けると間に取消が入ったとき両方で見つからない）。
  -- 同じ client_id が両方にあれば自分の家族の行を使う
  select h.* into v_hit
  from (
    select 'stamp'::text as kind, s.id, s.family_id, s.routine_id, s.member_id, s.date, s.client_id,
           s.created_by, s.created_at
    from public.stamps s
    where s.client_id = p_client_id
    union all
    select 'canceled'::text, c.stamp_id, c.family_id, c.routine_id, c.member_id, c.date, c.client_id,
           c.created_by, c.stamped_at
    from private.stamp_cancellations c
    where c.client_id = p_client_id
  ) h
  order by (h.family_id = v_family_id) desc, h.kind
  limit 1;

  if found then
    if v_hit.family_id = v_family_id
      and v_hit.routine_id = p_routine_id
      and v_hit.member_id = p_member_id
      and v_hit.date = p_date then
      v_stamp := row(v_hit.id, v_hit.family_id, v_hit.routine_id, v_hit.member_id, v_hit.date,
                     v_hit.client_id, v_hit.created_by, v_hit.created_at)::public.stamps;
      return private.stamp_result(
        case v_hit.kind when 'stamp' then 'replayed' else 'canceled' end, 0, v_balance, v_stamp
      ) || jsonb_build_object('bonuses', '[]'::jsonb);
    end if;
    raise exception using errcode = 'SC003', message = 'client_id_conflict';
  end if;

  -- (5) 今日だけ
  if p_date <> private.family_date(v_family_id, now()) then
    raise exception using errcode = 'SC001', message = 'not_today';
  end if;

  -- (6) 押せる組（detail の順は D-202 の後ろに not_scheduled）
  if not exists (
    select 1 from public.members m
    where m.id = p_member_id and m.family_id = v_family_id
  ) then
    raise exception using errcode = 'SC002', message = 'not_assignable', detail = 'member_not_in_family';
  end if;

  select r.archived_at, r.rule into v_archived_at, v_rule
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

  if not private.is_scheduled(v_rule, p_date) then
    raise exception using errcode = 'SC002', message = 'not_assignable', detail = 'not_scheduled';
  end if;

  -- (7) 同じ組の押印済み
  select * into v_stamp
  from public.stamps s
  where s.routine_id = p_routine_id
    and s.member_id = p_member_id
    and s.date = p_date;

  if found then
    return private.stamp_result('duplicate', 0, v_balance, v_stamp)
      || jsonb_build_object('bonuses', '[]'::jsonb);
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

  v_amount := private.stamp_amount(v_family_id, p_routine_id, p_member_id, p_date);
  perform private.post_energy(v_family_id, v_amount, 'stamp', v_stamp.id);
  v_bonuses := private.grant_bonuses(v_family_id, p_member_id, p_date);

  select s.energy_balance into v_balance from public.family_state s where s.family_id = v_family_id;

  return private.stamp_result('created', v_amount, v_balance, v_stamp)
    || jsonb_build_object('bonuses', v_bonuses);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.ledger_total(uuid, text[]) from public, anon, authenticated;
revoke execute on function private.post_energy(uuid, integer, text, uuid) from public, anon, authenticated;
revoke execute on function private.stamp_amount(uuid, uuid, uuid, date) from public, anon, authenticated;
revoke execute on function private.member_all_done(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function private.family_all_done(uuid, date) from public, anon, authenticated;
revoke execute on function private.grant_bonus(uuid, uuid, date, text) from public, anon, authenticated;
revoke execute on function private.grant_bonuses(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function private.revoke_bonus(uuid, uuid, date, text) from public, anon, authenticated;
revoke execute on function private.revoke_bonuses(uuid, uuid, date) from public, anon, authenticated;

-- create or replace は権限を変えないが、念のため E-002 と同じ状態に揃える
revoke execute on function public.stamp(uuid, uuid, date, uuid) from public, anon;
grant execute on function public.stamp(uuid, uuid, date, uuid) to authenticated;

alter table public.daily_bonuses enable row level security;
alter table private.stamp_cancellations enable row level security;

revoke all on table private.stamp_cancellations from public, anon, authenticated;

revoke insert, update, delete, truncate, references, trigger, maintain on table public.daily_bonuses
from anon, authenticated;
grant select on table public.daily_bonuses to anon, authenticated;

create policy daily_bonuses_select_own on public.daily_bonuses
  for select to authenticated using (public.is_family_member(family_id));
