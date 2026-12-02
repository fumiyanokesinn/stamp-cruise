-- E-062-be V-S1: 報告の記録と航行の状態（設計は docs/design/voyage.md の 5 章・6.2・6.3。決定は D-538・D-541）

-- 報告の記録 -----------------------------------------------------------------

-- やること × 人 × 日で 1 行。「まだ」に戻しても消さない。credited（進めた量）は減らない
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  routine_id uuid not null,
  member_id uuid not null,
  date date not null,
  outcome text not null check (outcome in ('done', 'not_done', 'pending')),
  credited smallint not null default 0 check (credited between 0 and 2),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (routine_id, member_id, date),
  foreign key (routine_id, family_id) references public.routines (id, family_id),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

create index reports_family_id_date_idx on public.reports (family_id, date);

-- 進む量と、やること 1 つの 1 日の上限。値を変える場所はここだけ
-- （上限を 2 より大きくするときは reports.credited の check も変える）
create function private.report_rule(
  out done integer,
  out not_done integer,
  out pending integer,
  out daily_limit integer
)
language sql
immutable
set search_path = ''
as $$
  select 2, 1, 0, 2;
$$;

-- アクアリス星の必要な量を 10 に（voyage.md 5.4） ------------------------------

update public.planets set required_energy = 10 where id = 'aquaris';

-- 向かっている途中の航行だけ。着いた航行はさわらない
update public.voyages v
set required = p.required_energy
from public.planets p
where p.id = v.planet_id
  and v.planet_id = 'aquaris'
  and v.status = 'traveling';

-- 着いて null になった家族・目的地を外した家族・ほかの惑星へ向かう家族も、アクアリス星の航行を指すようにする
update public.family_state s
set current_voyage_id = v.id,
    updated_at = now()
from public.voyages v
where v.family_id = s.family_id
  and v.planet_id = 'aquaris'
  and s.current_voyage_id is distinct from v.id;

-- 読む -----------------------------------------------------------------------

-- get_core_state の reports・voyage。E-061 の仮の関数の中身を入れる。家族チェックは呼び出し元で済ませること
create or replace function private.core_part_voyage(p_family_id uuid, p_today date) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'reports', coalesce((
      select jsonb_agg(
        jsonb_build_object('routine_id', r.routine_id, 'member_id', r.member_id, 'outcome', r.outcome)
        order by r.member_id, r.routine_id
      )
      from public.reports r
      where r.family_id = p_family_id and r.date = p_today and r.outcome <> 'pending'
    ), '[]'::jsonb),
    'voyage', (
      select jsonb_build_object(
        'id', v.id,
        'planet_id', v.planet_id,
        'planet_name', p.name,
        'status', v.status,
        'progress', v.progress,
        'required', v.required,
        'remaining', v.required - v.progress,
        'arrived_at', v.arrived_at
      )
      from public.family_state s
      join public.voyages v on v.id = s.current_voyage_id and v.family_id = s.family_id
      join public.planets p on p.id = v.planet_id
      where s.family_id = p_family_id
    )
  );
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.report_rule() from public, anon, authenticated;
revoke execute on function private.core_part_voyage(uuid, date) from public, anon, authenticated;

-- 自分の家族だけ読める。書き込みは report だけ
alter table public.reports enable row level security;

revoke all on table public.reports from public, anon, authenticated;
grant select on table public.reports to authenticated;

create policy reports_select_own on public.reports
  for select to authenticated using (public.is_family_member(family_id));
