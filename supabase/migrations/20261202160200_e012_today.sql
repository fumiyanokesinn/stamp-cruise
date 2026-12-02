-- E-012-be-1: get_today に all_done を足す（D-207 (c)）。今ある項目・順・エラーは変えない
-- （以下は E-011-be-3 の本体に all_done だけ足したもの）
-- E-011-be-3: 今日の予定の一覧 get_today（契約は D-204 (backend PM) (c)、順は D-142、予定の計算は D-141・D-143）
-- 予定の計算は private.is_scheduled（E-011-be-1）を使う。読むだけなのでロックしない

-- p_at の家族の日付の scheduled を、時間帯なし → 時間帯あり → anytime の順で返す。
-- 時間帯あり: 家族の 1 日は day_start_hour から始まるので、day_start_hour より前の時刻は同じ日の最後に回す
-- （day_start_hour 4 の 01:00 は 23:59 の後）。同じ時刻は区分の順・並び順。最後に id で順を決める
create or replace function public.get_today(p_family_id uuid, p_at timestamptz default now()) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_date date;
  v_day_start_hour integer;
  v_rows jsonb;
  v_all_done jsonb;
begin
  if p_family_id is null or p_at is null then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  -- D-206: 遠い未来の日時で予定の計算が重くなるのを防ぐ。範囲外（infinity 含む）は家族チェックより先に拒否
  if p_at < timestamptz '2000-01-01 00:00:00+00' or p_at >= timestamptz '2100-01-01 00:00:00+00' then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;
  if not public.is_family_member(p_family_id) then
    raise exception using errcode = '42501', message = 'not_family_member';
  end if;

  select f.day_start_hour into v_day_start_hour from public.families f where f.id = p_family_id;
  v_date := private.family_date(p_family_id, p_at);

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'routine_id', t.id,
      'title', t.title,
      'icon', t.icon,
      'freq', t.freq,
      'section', case when t.freq = 'anytime' then 'anytime' else 'scheduled' end,
      'time_of_day', t.time_of_day,
      'sort_order', t.sort_order,
      'assignees', (
        select coalesce(jsonb_agg(
          jsonb_build_object('member_id', m.id, 'stamp_id', s.id) order by m.created_at, m.id
        ), '[]'::jsonb)
        from public.routine_assignees ra
        join public.members m on m.id = ra.member_id and m.family_id = ra.family_id
        left join public.stamps s
          on s.routine_id = ra.routine_id and s.member_id = ra.member_id and s.date = v_date
        where ra.routine_id = t.id
      )
    )
    order by t.grp, t.minutes, t.freq_order, t.sort_order, t.id
  ), '[]'::jsonb)
  into v_rows
  from (
    select
      r.id, r.title, r.icon, r.freq, r.time_of_day, r.sort_order,
      case
        when r.freq = 'anytime' then 2
        when r.time_of_day is null then 0
        else 1
      end as grp,
      case
        when r.freq = 'anytime' or r.time_of_day is null then 0
        else split_part(r.time_of_day, ':', 1)::integer * 60 + split_part(r.time_of_day, ':', 2)::integer
          + case when split_part(r.time_of_day, ':', 1)::integer < v_day_start_hour then 1440 else 0 end
      end as minutes,
      case r.freq
        when 'daily' then 1
        when 'weekly' then 2
        when 'monthly' then 3
        when 'yearly' then 4
        when 'once' then 5
        else 6
      end as freq_order
    from public.routines r
    where r.family_id = p_family_id
      and r.archived_at is null
      and private.is_scheduled(r.rule, v_date)
  ) t;

  -- 全達成: その日の daily_bonuses に取り消していない行があるとき true。メンバーは家族の全員（固定順）
  select jsonb_build_object(
    'family', exists (
      select 1 from public.daily_bonuses b
      where b.family_id = p_family_id and b.date = v_date and b.kind = 'family' and b.canceled_at is null
    ),
    'members', coalesce(jsonb_agg(
      jsonb_build_object(
        'member_id', m.id,
        'all_done', exists (
          select 1 from public.daily_bonuses b
          where b.family_id = p_family_id and b.date = v_date and b.kind = 'member'
            and b.member_id = m.id and b.canceled_at is null
        )
      ) order by m.created_at, m.id
    ), '[]'::jsonb)
  )
  into v_all_done
  from public.members m
  where m.family_id = p_family_id;

  return jsonb_build_object('date', to_char(v_date, 'YYYY-MM-DD'), 'rows', v_rows, 'all_done', v_all_done);
end;
$$;

revoke execute on function public.get_today(uuid, timestamptz) from public, anon;
grant execute on function public.get_today(uuid, timestamptz) to authenticated;
