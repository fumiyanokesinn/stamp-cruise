-- E-012-be-1: unstamp（契約は D-207 (backend PM) (a)）
-- 判定順: (1) null (2) 家族チェック (3) family_state FOR UPDATE (4) 取消済み → replayed (5) 今日でない (6) 取消

create function private.unstamp_result(
  p_outcome text,
  p_energy_removed integer,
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

create function public.unstamp(p_stamp_id uuid) returns jsonb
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
  v_amount integer;
  v_removed integer;
  v_revoked jsonb;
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
    return private.unstamp_result('replayed', v_cancel.energy_removed, v_cancel.revoked_bonuses, v_balance, v_stamp);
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

  -- (6) 取消。引く順は 押印の分 → 個人のボーナス → 家族のボーナス。残高で足りる分だけ（0 未満にしない）
  v_amount := private.ledger_total(v_stamp.id, array['stamp', 'unstamp']);
  v_removed := greatest(least(v_amount, v_balance), 0);
  perform private.post_energy(v_family_id, -v_removed, 'unstamp', v_stamp.id);

  delete from public.stamps s where s.id = v_stamp.id;

  v_revoked := private.revoke_bonuses(v_family_id, v_stamp.member_id, v_stamp.date);

  insert into private.stamp_cancellations (
    stamp_id, family_id, routine_id, member_id, date, client_id, created_by, stamped_at,
    energy_removed, revoked_bonuses, canceled_by
  ) values (
    v_stamp.id, v_stamp.family_id, v_stamp.routine_id, v_stamp.member_id, v_stamp.date, v_stamp.client_id,
    v_stamp.created_by, v_stamp.created_at, v_removed, v_revoked, v_caller_id
  );

  select s.energy_balance into v_balance from public.family_state s where s.family_id = v_family_id;

  return private.unstamp_result('canceled', v_removed, v_revoked, v_balance, v_stamp);
end;
$$;

revoke execute on function private.unstamp_result(text, integer, jsonb, integer, public.stamps) from public, anon, authenticated;
revoke execute on function public.unstamp(uuid) from public, anon;
grant execute on function public.unstamp(uuid) to authenticated;
