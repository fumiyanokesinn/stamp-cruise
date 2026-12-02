-- E-020-be-1: 押印・取消・ボーナス取消を航行に合わせる（契約は D-209 (backend PM) (d)・(e)。元は 20261202160000・20261202160100）
-- 押印: 押印の額とボーナスを全部付けた後に、その合計だけを 1 回で進捗へ移す（前からの残高は移さない）
-- 取消: 引く順（押印 → 個人 → 家族）ごとに、残高 → 今の目的地の進捗から引く。足りない分は引かない（D-045）
-- 判定順は変えない

alter table private.stamp_cancellations
  add column voyage_energy_removed integer not null default 0 check (voyage_energy_removed >= 0);

-- ボーナス取消 ----------------------------------------------------------------

-- 付いているボーナス 1 つを取り消す。残高 → 今の目的地の進捗の順に引く。付いていなければ null
-- 戻り値: {"kind", "member_id", "energy_removed"（引けた額）, "voyage_energy_removed"（そのうち進捗から引いた額）}
create or replace function private.revoke_bonus(p_family_id uuid, p_member_id uuid, p_date date, p_kind text) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_reason text := 'bonus_' || p_kind;
  v_row public.daily_bonuses;
  v_withdrawn jsonb;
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

  update public.daily_bonuses b set canceled_at = now() where b.id = v_row.id;

  v_withdrawn := private.withdraw_energy(
    p_family_id,
    private.ledger_total(v_row.id, array[v_reason, v_reason || '_cancel']),
    v_reason || '_cancel',
    v_row.id
  );

  return jsonb_build_object(
    'kind', p_kind,
    'member_id', p_member_id,
    'energy_removed', (v_withdrawn ->> 'removed')::integer,
    'voyage_energy_removed', (v_withdrawn ->> 'from_progress')::integer
  );
end;
$$;

-- 戻り値の型を変えるので drop → create。revoked は member → family の順で kind・member_id・energy_removed だけ（D-207 の形のまま）
drop function private.revoke_bonuses(uuid, uuid, date);

create function private.revoke_bonuses(
  p_family_id uuid,
  p_member_id uuid,
  p_date date,
  out revoked jsonb,
  out voyage_energy_removed integer
)
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_bonus jsonb;
begin
  revoked := '[]'::jsonb;
  voyage_energy_removed := 0;

  if not private.member_all_done(p_family_id, p_member_id, p_date) then
    v_bonus := private.revoke_bonus(p_family_id, p_member_id, p_date, 'member');
    if v_bonus is not null then
      revoked := revoked || jsonb_build_array(v_bonus - 'voyage_energy_removed');
      voyage_energy_removed := voyage_energy_removed + (v_bonus ->> 'voyage_energy_removed')::integer;
    end if;
  end if;

  if not private.family_all_done(p_family_id, p_date) then
    v_bonus := private.revoke_bonus(p_family_id, null, p_date, 'family');
    if v_bonus is not null then
      revoked := revoked || jsonb_build_array(v_bonus - 'voyage_energy_removed');
      voyage_energy_removed := voyage_energy_removed + (v_bonus ->> 'voyage_energy_removed')::integer;
    end if;
  end if;
end;
$$;

-- stamp の置き換え -----------------------------------------------------------

-- 20261202160000 の本体のまま。足したのは戻り値の voyage_energy_added・arrived_planet_id と、(8) の最後の移し替えだけ
-- （created 以外は 0 と null）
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
  v_gained integer;
  v_voyage jsonb;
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
      ) || jsonb_build_object('bonuses', '[]'::jsonb, 'voyage_energy_added', 0, 'arrived_planet_id', null::text);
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
      || jsonb_build_object('bonuses', '[]'::jsonb, 'voyage_energy_added', 0, 'arrived_planet_id', null::text);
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

  -- その押印で得た額（押印 + ボーナス）だけを、1 回で今の目的地の進捗へ移す。前からあった残高は移さない
  select v_amount + coalesce(sum((b ->> 'energy_added')::integer), 0)::integer into v_gained
  from jsonb_array_elements(v_bonuses) b;

  v_voyage := private.advance_voyage(v_family_id, v_gained);

  select s.energy_balance into v_balance from public.family_state s where s.family_id = v_family_id;

  return private.stamp_result('created', v_amount, v_balance, v_stamp)
    || jsonb_build_object(
      'bonuses', v_bonuses,
      'voyage_energy_added', (v_voyage ->> 'moved')::integer,
      'arrived_planet_id', v_voyage ->> 'arrived_planet_id'
    );
end;
$$;

-- unstamp の置き換え ---------------------------------------------------------

-- 引数が増えるので drop → create
drop function private.unstamp_result(text, integer, jsonb, integer, public.stamps);

create function private.unstamp_result(
  p_outcome text,
  p_energy_removed integer,
  p_voyage_energy_removed integer,
  p_revoked_bonuses jsonb,
  p_energy_balance integer,
  p_stamp public.stamps
) returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'outcome', p_outcome,
    'energy_removed', p_energy_removed,
    'voyage_energy_removed', p_voyage_energy_removed,
    'revoked_bonuses', p_revoked_bonuses,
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

-- 判定順は 20261202160100 のまま: (1) null (2) 家族チェック (3) family_state FOR UPDATE (4) 取消済み → replayed (5) 今日でない (6) 取消
-- voyage_energy_removed は押印とボーナスの合計（進捗から戻した額）。replayed は 1 回目と同じ値
create or replace function public.unstamp(p_stamp_id uuid) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_family_id uuid;
  v_caller_id uuid;
  v_balance integer;
  v_cancel private.stamp_cancellations;
  v_stamp public.stamps;
  v_withdrawn jsonb;
  v_removed integer;
  v_voyage_removed integer;
  v_revoked record;
begin
  -- (1) 引数
  if p_stamp_id is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (2) 家族チェック。stamps と取消の記録を 1 つの SQL 文で一緒に調べる。在るかどうかは教えない
  select x.family_id into v_family_id
  from (
    select s.family_id from public.stamps s where s.id = p_stamp_id
    union all
    select c.family_id from private.stamp_cancellations c where c.stamp_id = p_stamp_id
  ) x
  limit 1;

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

  -- (4) 取消済み（日が変わった後でも）。1 回目と同じ値を返し、何も書かない
  select * into v_cancel
  from private.stamp_cancellations c
  where c.stamp_id = p_stamp_id;

  if found then
    v_stamp := row(v_cancel.stamp_id, v_cancel.family_id, v_cancel.routine_id, v_cancel.member_id,
                   v_cancel.date, v_cancel.client_id, v_cancel.created_by, v_cancel.stamped_at)::public.stamps;
    return private.unstamp_result(
      'replayed', v_cancel.energy_removed, v_cancel.voyage_energy_removed, v_cancel.revoked_bonuses, v_balance, v_stamp
    );
  end if;

  select * into v_stamp
  from public.stamps s
  where s.id = p_stamp_id;

  if not found then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  -- (5) 今日だけ
  if v_stamp.date <> private.family_date(v_family_id, now()) then
    raise exception using errcode = 'SC001', message = 'not_today';
  end if;

  -- (6) 取消。引く順は 押印の分 → 個人のボーナス → 家族のボーナス。それぞれ残高 → 今の目的地の進捗の順。足りない分は引かない
  v_withdrawn := private.withdraw_energy(
    v_family_id,
    private.ledger_total(v_stamp.id, array['stamp', 'unstamp']),
    'unstamp',
    v_stamp.id
  );
  v_removed := (v_withdrawn ->> 'removed')::integer;

  delete from public.stamps s where s.id = v_stamp.id;

  select * into v_revoked from private.revoke_bonuses(v_family_id, v_stamp.member_id, v_stamp.date);
  v_voyage_removed := (v_withdrawn ->> 'from_progress')::integer + v_revoked.voyage_energy_removed;

  insert into private.stamp_cancellations (
    stamp_id, family_id, routine_id, member_id, date, client_id, created_by, stamped_at,
    energy_removed, revoked_bonuses, canceled_by, voyage_energy_removed
  ) values (
    v_stamp.id, v_stamp.family_id, v_stamp.routine_id, v_stamp.member_id, v_stamp.date, v_stamp.client_id,
    v_stamp.created_by, v_stamp.created_at, v_removed, v_revoked.revoked, v_caller_id, v_voyage_removed
  );

  select s.energy_balance into v_balance from public.family_state s where s.family_id = v_family_id;

  return private.unstamp_result('canceled', v_removed, v_voyage_removed, v_revoked.revoked, v_balance, v_stamp);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.revoke_bonus(uuid, uuid, date, text) from public, anon, authenticated;
revoke execute on function private.revoke_bonuses(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function private.unstamp_result(text, integer, integer, jsonb, integer, public.stamps)
  from public, anon, authenticated;

-- create or replace は権限を変えないが、念のため揃える
revoke execute on function public.stamp(uuid, uuid, date, uuid) from public, anon;
grant execute on function public.stamp(uuid, uuid, date, uuid) to authenticated;
revoke execute on function public.unstamp(uuid) from public, anon;
grant execute on function public.unstamp(uuid) to authenticated;
