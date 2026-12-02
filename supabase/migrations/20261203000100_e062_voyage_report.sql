-- E-062-be V-S2: 報告の RPC と航行を進める関数（設計は docs/design/voyage.md の 6.1・6.2・12 章。決定は D-538・D-541）

-- 仮の関数。本物（E-063-be）が無いときだけ作る。本物がある環境では何もしない
do $do$
begin
  if to_regprocedure('private.apply_explore(uuid, integer, uuid)') is null then
    create function private.apply_explore(p_family_id uuid, p_amount integer, p_client_id uuid) returns jsonb
    language sql
    volatile
    set search_path = ''
    as $$
      select '{}'::jsonb;
    $$;

    revoke execute on function private.apply_explore(uuid, integer, uuid) from public, anon, authenticated;
  end if;
end;
$do$;

-- 今の航行を p_n だけ進める。着いていれば全量を、満ちた回は余りを探検へ渡す。
-- 呼ぶ側（report）が begin_write を済ませていること。鍵の順は family_state → voyages → explore の表
create function private.advance_progress(p_family_id uuid, p_n integer, p_client_id uuid) returns void
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_voyage public.voyages;
  v_moved integer;
begin
  -- (1)
  if p_n is null or p_n <= 0 then
    return;
  end if;

  -- (2) 航行が無ければ何もしない（報告の記録は残る）
  select v.* into v_voyage
  from public.family_state s
  join public.voyages v on v.id = s.current_voyage_id and v.family_id = s.family_id
  where s.family_id = p_family_id
  for update of v;

  if not found then
    return;
  end if;

  -- (3) 着いたあとは全部を探検へ
  if v_voyage.status = 'arrived' then
    perform private.apply_explore(p_family_id, p_n, p_client_id);
    return;
  end if;

  -- (4)(5) apply_explore は着いている航行を探すので、着いたことを先に書く。current_voyage_id は外さない
  v_moved := least(p_n, v_voyage.required - v_voyage.progress);

  update public.voyages v
  set progress = v.progress + v_moved,
      status = case when v.progress + v_moved >= v.required then 'arrived' else 'traveling' end,
      arrived_at = case when v.progress + v_moved >= v.required then now() end
  where v.id = v_voyage.id;

  -- (6) 余り
  if p_n > v_moved then
    perform private.apply_explore(p_family_id, p_n - v_moved, p_client_id);
  end if;
end;
$$;

-- 自分のやること 1 つの、今日の報告。判定順は voyage.md 6.1 の番号どおり。エラーのときは何も書かない
create function public.report(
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
  v_credited integer;
  v_n integer;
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

  select r.credited into v_credited
  from public.reports r
  where r.routine_id = p_routine_id and r.member_id = w.member_id and r.date = p_date;

  v_credited := coalesce(v_credited, 0);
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

  -- (8)
  if v_n >= 1 then
    perform private.advance_progress(w.family_id, v_n, p_client_id);
  end if;

  -- (9)
  return private.finish_write(w.family_id, w.member_id);
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.advance_progress(uuid, integer, uuid) from public, anon, authenticated;

revoke execute on function public.report(uuid, date, text, uuid) from public, anon;
grant execute on function public.report(uuid, date, text, uuid) to authenticated;

-- 古い RPC は reports の上限を通らずにバーを動かせるので、呼べなくする（関数は残す。voyage.md 12 章・D-539）
revoke execute on function public.stamp(uuid, uuid, date, uuid) from public, anon, authenticated;
revoke execute on function public.unstamp(uuid) from public, anon, authenticated;
revoke execute on function public.get_voyage(uuid) from public, anon, authenticated;
revoke execute on function public.set_destination(uuid, text, uuid) from public, anon, authenticated;
revoke execute on function public.clear_destination(uuid, uuid) from public, anon, authenticated;
