-- E-011-be-1: 繰り返し規則の列・規則の検査・予定日の計算・既存の行の移し替え（契約は D-204 (backend PM)、
-- 根拠は D-140・D-141・D-145・D-147 (PdM provisional)）。編集の RPC と get_today は次の migration が作る

-- 補助の関数（private。API に公開しない）-------------------------------------------------

-- 規則の 10 キーを必ずこの形・この順で作る。使わない項目は JSON の null
create function private.rule_json(
  p_freq text,
  p_interval integer,
  p_weekdays integer[],
  p_month_day integer,
  p_week_of_month integer,
  p_weekday integer,
  p_month integer,
  p_start_date date,
  p_until date,
  p_count integer
) returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'freq', p_freq,
    'interval', p_interval,
    'weekdays', p_weekdays,
    'month_day', p_month_day,
    'week_of_month', p_week_of_month,
    'weekday', p_weekday,
    'month', p_month,
    'start_date', to_char(p_start_date, 'YYYY-MM-DD'),
    'until', to_char(p_until, 'YYYY-MM-DD'),
    'count', p_count
  );
$$;

-- "YYYY-MM-DD" の JSON 文字列だけを日付にする。型違い・形式違い・存在しない日（2026-02-30）は null
create function private.parse_rule_date(p_value jsonb) returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_text text;
begin
  if p_value is null or jsonb_typeof(p_value) <> 'string' then
    return null;
  end if;
  v_text := p_value #>> '{}';
  if v_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    return null;
  end if;
  return make_date(substr(v_text, 1, 4)::integer, substr(v_text, 6, 2)::integer, substr(v_text, 9, 2)::integer);
exception
  when others then
    return null;
end;
$$;

-- キーがあり、JSON の null でもない
create function private.rule_has(p_rule jsonb, p_key text) returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_rule ? p_key and jsonb_typeof(p_rule -> p_key) <> 'null';
$$;

-- キーの値が整数で p_min〜p_max に入るときだけその値。無い・型違い・小数・範囲外は null
create function private.rule_int(p_rule jsonb, p_key text, p_min integer, p_max integer) returns integer
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_value numeric;
begin
  if not private.rule_has(p_rule, p_key) or jsonb_typeof(p_rule -> p_key) <> 'number' then
    return null;
  end if;
  v_value := (p_rule ->> p_key)::numeric;
  if v_value <> trunc(v_value) or v_value < p_min or v_value > p_max then
    return null;
  end if;
  return v_value::integer;
end;
$$;

create function private.days_in_month(p_year integer, p_month integer) returns integer
language sql
immutable
set search_path = ''
as $$
  select case
    when p_month in (4, 6, 9, 11) then 30
    when p_month = 2 then case when (p_year % 4 = 0 and p_year % 100 <> 0) or p_year % 400 = 0 then 29 else 28 end
    else 31
  end;
$$;

-- その年月の予定の日。p_month_day があれば「N 日」（その月に無ければ月末）、無ければ「第 N ◯曜日」
-- （p_week_of_month は 1〜5 か -1 = 最後。第 5 が無い月は null）
create function private.month_occurrence(
  p_month_day integer,
  p_week_of_month integer,
  p_weekday integer,
  p_year integer,
  p_month integer
) returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_last integer := private.days_in_month(p_year, p_month);
  v_day integer;
begin
  if p_month_day is not null then
    return make_date(p_year, p_month, least(p_month_day, v_last));
  end if;
  if p_week_of_month = -1 then
    v_day := v_last - ((extract(isodow from make_date(p_year, p_month, v_last))::integer - p_weekday + 7) % 7);
  else
    v_day := 1 + ((p_weekday - extract(isodow from make_date(p_year, p_month, 1))::integer + 7) % 7)
      + 7 * (p_week_of_month - 1);
    if v_day > v_last then
      return null;
    end if;
  end if;
  return make_date(p_year, p_month, v_day);
end;
$$;

-- 規則の検査と整形 -------------------------------------------------------------

-- 検査して 10 キーの形に整える。だめなら SC021 invalid_rule。detail は D-204 (d) の順で最初の 1 つ:
-- rule → freq → interval → weekdays → month_day → week_of_month → weekday → month → start_date → until → count → combination
create function private.normalize_rule(p_rule jsonb) returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  c_keys constant text[] := array[
    'freq', 'interval', 'weekdays', 'month_day', 'week_of_month', 'weekday', 'month', 'start_date', 'until', 'count'
  ];
  v_freq text;
  v_interval integer;
  v_weekdays integer[];
  v_month_day integer;
  v_week_of_month integer;
  v_weekday integer;
  v_month integer;
  v_start date;
  v_until date;
  v_count integer;
  v_element jsonb;
  v_number numeric;
  v_has_month_day boolean;
  v_has_week_of_month boolean;
  v_has_weekday boolean;
begin
  if p_rule is null or jsonb_typeof(p_rule) <> 'object'
    or exists (select 1 from jsonb_object_keys(p_rule) k where k <> all (c_keys)) then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'rule';
  end if;

  -- freq
  if private.rule_has(p_rule, 'freq') and jsonb_typeof(p_rule -> 'freq') = 'string' then
    v_freq := p_rule ->> 'freq';
  end if;
  if v_freq is null or v_freq not in ('once', 'daily', 'weekly', 'monthly', 'yearly', 'anytime') then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'freq';
  end if;

  -- interval（必須。once・anytime は 1）
  v_interval := private.rule_int(p_rule, 'interval', 1, 99);
  if v_interval is null or (v_freq in ('once', 'anytime') and v_interval <> 1) then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'interval';
  end if;

  -- weekdays（weekly だけ。ISO 1〜7 の重ならない 1 つ以上。昇順にそろえる）
  if v_freq = 'weekly' then
    if not private.rule_has(p_rule, 'weekdays') or jsonb_typeof(p_rule -> 'weekdays') <> 'array'
      or jsonb_array_length(p_rule -> 'weekdays') = 0 then
      raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekdays';
    end if;
    v_weekdays := '{}';
    for v_element in select e from jsonb_array_elements(p_rule -> 'weekdays') e loop
      if jsonb_typeof(v_element) <> 'number' then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekdays';
      end if;
      v_number := (v_element #>> '{}')::numeric;
      if v_number <> trunc(v_number) or v_number < 1 or v_number > 7 or v_number::integer = any (v_weekdays) then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekdays';
      end if;
      v_weekdays := v_weekdays || v_number::integer;
    end loop;
    select array_agg(w order by w) into v_weekdays from unnest(v_weekdays) w;
  elsif private.rule_has(p_rule, 'weekdays') then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekdays';
  end if;

  -- month_day（monthly は任意の 1〜31、yearly は必須で month の最大日まで）
  v_has_month_day := private.rule_has(p_rule, 'month_day');
  if v_freq in ('monthly', 'yearly') then
    if v_has_month_day or v_freq = 'yearly' then
      v_month_day := private.rule_int(p_rule, 'month_day', 1, 31);
      if v_month_day is null then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'month_day';
      end if;
    end if;
    -- month が不正なときは比べない（detail は month になる）
    if v_freq = 'yearly' then
      v_month := private.rule_int(p_rule, 'month', 1, 12);
      if v_month is not null and v_month_day > private.days_in_month(2000, v_month) then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'month_day';
      end if;
    end if;
  elsif v_has_month_day then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'month_day';
  end if;

  -- week_of_month（monthly だけ。1〜5 か -1）
  v_has_week_of_month := private.rule_has(p_rule, 'week_of_month');
  if v_freq = 'monthly' then
    if v_has_week_of_month then
      v_week_of_month := private.rule_int(p_rule, 'week_of_month', -1, 5);
      if v_week_of_month is null or v_week_of_month = 0 then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'week_of_month';
      end if;
    end if;
  elsif v_has_week_of_month then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'week_of_month';
  end if;

  -- weekday（monthly だけ。ISO 1〜7）
  v_has_weekday := private.rule_has(p_rule, 'weekday');
  if v_freq = 'monthly' then
    if v_has_weekday then
      v_weekday := private.rule_int(p_rule, 'weekday', 1, 7);
      if v_weekday is null then
        raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekday';
      end if;
    end if;
  elsif v_has_weekday then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'weekday';
  end if;

  -- month（yearly だけ。必須）
  if v_freq = 'yearly' then
    if v_month is null then
      raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'month';
    end if;
  elsif private.rule_has(p_rule, 'month') then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'month';
  end if;

  -- start_date（必須。2000-01-01〜2099-12-31）
  v_start := private.parse_rule_date(p_rule -> 'start_date');
  if v_start is null or v_start < date '2000-01-01' or v_start > date '2099-12-31' then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'start_date';
  end if;

  -- until（once・anytime は持たない。start_date 以上 2099-12-31 以下）
  if private.rule_has(p_rule, 'until') then
    v_until := private.parse_rule_date(p_rule -> 'until');
    if v_freq in ('once', 'anytime') or v_until is null or v_until < v_start or v_until > date '2099-12-31' then
      raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'until';
    end if;
  end if;

  -- count（once・anytime は持たない。1〜999）
  if private.rule_has(p_rule, 'count') then
    v_count := private.rule_int(p_rule, 'count', 1, 999);
    if v_freq in ('once', 'anytime') or v_count is null then
      raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'count';
    end if;
  end if;

  -- combination: monthly の month_day と（week_of_month, weekday）は一方だけ、until と count は同時に持たない
  if v_freq = 'monthly'
    and ((v_has_month_day and (v_has_week_of_month or v_has_weekday))
      or (not v_has_month_day and not (v_has_week_of_month and v_has_weekday))) then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'combination';
  end if;
  if v_until is not null and v_count is not null then
    raise exception using errcode = 'SC021', message = 'invalid_rule', detail = 'combination';
  end if;

  return private.rule_json(
    v_freq, v_interval, v_weekdays, v_month_day, v_week_of_month, v_weekday, v_month, v_start, v_until, v_count
  );
end;
$$;

-- 予定日の計算（D-141）-----------------------------------------------------------

-- 整えた規則（normalize_rule の戻り）と日付だけで決まる。日を 1 日ずつ数えず、回数は番号を式で求める
-- （第 5 週の「毎月 第 5 ◯曜日」だけ、周期の月を数える）。anytime は start_date 以後ずっと true なので、
-- 全達成に数えるかは freq <> 'anytime' で見分ける
create function private.is_scheduled(p_rule jsonb, p_date date) returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_freq text := p_rule ->> 'freq';
  v_interval integer := (p_rule ->> 'interval')::integer;
  v_start date := private.parse_rule_date(p_rule -> 'start_date');
  v_until date := private.parse_rule_date(p_rule -> 'until');
  v_count integer := (p_rule ->> 'count')::integer;
  v_month_day integer := (p_rule ->> 'month_day')::integer;
  v_week_of_month integer := (p_rule ->> 'week_of_month')::integer;
  v_weekday integer := (p_rule ->> 'weekday')::integer;
  v_month integer := (p_rule ->> 'month')::integer;
  v_weekdays integer[];
  v_diff integer;
  v_cycles integer;
  v_dow_date integer;
  v_dow_start integer;
  v_index integer;
  v_first date;
  v_month_index integer;
  v_k integer;
  v_occurrence date;
begin
  if p_date is null or v_start is null or p_date < v_start or (v_until is not null and p_date > v_until) then
    return false;
  end if;

  if v_freq = 'anytime' then
    return true;
  elsif v_freq = 'once' then
    return p_date = v_start;

  elsif v_freq = 'daily' then
    v_diff := p_date - v_start;
    if v_diff % v_interval <> 0 then
      return false;
    end if;
    v_index := v_diff / v_interval + 1;

  elsif v_freq = 'weekly' then
    select array_agg(w::integer) into v_weekdays from jsonb_array_elements_text(p_rule -> 'weekdays') w;
    v_dow_date := extract(isodow from p_date)::integer;
    if not v_dow_date = any (v_weekdays) then
      return false;
    end if;
    v_dow_start := extract(isodow from v_start)::integer;
    -- 週は月曜始まり。start_date の週から数えた週の差
    v_diff := ((p_date - (v_dow_date - 1)) - (v_start - (v_dow_start - 1))) / 7;
    if v_diff % v_interval <> 0 then
      return false;
    end if;
    v_cycles := v_diff / v_interval;
    if v_count is not null then
      -- start_date の週は start_date 以後の曜日だけ、判定日の週は判定日までの曜日だけ数える
      if v_cycles = 0 then
        select count(*) into v_index from unnest(v_weekdays) w where w >= v_dow_start and w <= v_dow_date;
      else
        select count(*) filter (where w >= v_dow_start) + (v_cycles - 1) * cardinality(v_weekdays)
          + count(*) filter (where w <= v_dow_date)
        into v_index from unnest(v_weekdays) w;
      end if;
    end if;

  elsif v_freq = 'monthly' then
    v_diff := (extract(year from p_date)::integer * 12 + extract(month from p_date)::integer)
      - (extract(year from v_start)::integer * 12 + extract(month from v_start)::integer);
    if v_diff % v_interval <> 0 then
      return false;
    end if;
    if private.month_occurrence(
      v_month_day, v_week_of_month, v_weekday, extract(year from p_date)::integer, extract(month from p_date)::integer
    ) is distinct from p_date then
      return false;
    end if;
    v_cycles := v_diff / v_interval;
    if v_count is not null then
      v_month_index := extract(year from v_start)::integer * 12 + extract(month from v_start)::integer - 1;
      if v_week_of_month = 5 then
        -- 第 5 が無い月は予定が無いので、周期の月を 1 つずつ数える（count を超えたら止める）
        v_index := 0;
        for v_k in 0..v_cycles loop
          v_occurrence := private.month_occurrence(
            null, 5, v_weekday,
            (v_month_index + v_k * v_interval) / 12, (v_month_index + v_k * v_interval) % 12 + 1
          );
          if v_occurrence is not null and v_occurrence >= v_start then
            v_index := v_index + 1;
            exit when v_index > v_count;
          end if;
        end loop;
      else
        -- 周期ごとに 1 回。最初の月の予定が start_date より前なら、その 1 回は数えない
        v_occurrence := private.month_occurrence(
          v_month_day, v_week_of_month, v_weekday, v_month_index / 12, v_month_index % 12 + 1
        );
        v_index := v_cycles + 1 - case when v_occurrence < v_start then 1 else 0 end;
      end if;
    end if;

  else -- yearly
    if extract(month from p_date)::integer <> v_month then
      return false;
    end if;
    v_diff := extract(year from p_date)::integer - extract(year from v_start)::integer;
    if v_diff % v_interval <> 0 then
      return false;
    end if;
    if private.month_occurrence(v_month_day, null, null, extract(year from p_date)::integer, v_month)
      is distinct from p_date then
      return false;
    end if;
    v_cycles := v_diff / v_interval;
    if v_count is not null then
      v_occurrence := private.month_occurrence(v_month_day, null, null, extract(year from v_start)::integer, v_month);
      v_index := v_cycles + 1 - case when v_occurrence < v_start then 1 else 0 end;
    end if;
  end if;

  return v_count is null or v_index <= v_count;
end;
$$;

-- 既存の行の移し替え（D-145）-----------------------------------------------------

-- E-002 の frequency・weekdays・month_days を D-140 の規則にする。start_date は呼ぶ側が created_at の
-- 家族の日付で渡す。D-145 に無い形（壊れた行を作らないため）: 曜日なし・範囲外だけの weekly は開始日の曜日、
-- 日付なし・範囲外だけの monthly は開始日の日。monthly の日付が複数なら最小の日だけ
create function private.legacy_rule(
  p_frequency text,
  p_weekdays smallint[],
  p_month_days smallint[],
  p_start_date date
) returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_weekdays integer[];
  v_month_day integer;
begin
  if p_frequency = 'daily' then
    return private.rule_json('daily', 1, null, null, null, null, null, p_start_date, null, null);
  elsif p_frequency = 'weekly' then
    select array_agg(distinct w::integer order by w::integer) into v_weekdays
    from unnest(p_weekdays) w where w between 1 and 7;
    return private.rule_json(
      'weekly', 1, coalesce(v_weekdays, array[extract(isodow from p_start_date)::integer]),
      null, null, null, null, p_start_date, null, null
    );
  elsif p_frequency = 'monthly' then
    select min(d::integer) into v_month_day from unnest(p_month_days) d where d between 1 and 31;
    return private.rule_json(
      'monthly', 1, null, coalesce(v_month_day, extract(day from p_start_date)::integer),
      null, null, null, p_start_date, null, null
    );
  elsif p_frequency = 'irregular' then
    return private.rule_json('anytime', 1, null, null, null, null, null, p_start_date, null, null);
  end if;
  -- E-002 の frequency の check と同じ 23514（insert の前に trigger が走るため）
  raise exception using errcode = '23514', message = 'invalid legacy frequency';
end;
$$;

-- rule なしの insert（E-002 の seed・テストは frequency・sort_order だけを渡す）を移し替えで埋める
create function private.routines_fill_rule() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.rule is null then
    new.rule := private.legacy_rule(
      new.frequency, new.weekdays, new.month_days, private.family_date(new.family_id, new.created_at)
    );
  end if;
  return new;
end;
$$;

-- 列と制約（D-204 (e)。古い列と check は変えない）--------------------------------

alter table public.routines add column rule jsonb;

update public.routines r
set rule = private.legacy_rule(
  r.frequency, r.weekdays, r.month_days, private.family_date(r.family_id, r.created_at)
);

alter table public.routines alter column rule set not null;

alter table public.routines
  add column freq text generated always as (rule ->> 'freq') stored not null,
  add column time_of_day text,
  add column client_id uuid,
  add column create_request jsonb,
  add constraint routines_freq_check check (freq in ('once', 'daily', 'weekly', 'monthly', 'yearly', 'anytime')),
  add constraint routines_time_of_day_check check (time_of_day ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  add constraint routines_client_id_key unique (client_id);

create trigger routines_fill_rule
before insert on public.routines
for each row execute function private.routines_fill_rule();

-- 権限: private の関数は API から呼べない --------------------------------------------

revoke execute on function private.rule_json(text, integer, integer[], integer, integer, integer, integer, date, date, integer) from public, anon, authenticated;
revoke execute on function private.parse_rule_date(jsonb) from public, anon, authenticated;
revoke execute on function private.rule_has(jsonb, text) from public, anon, authenticated;
revoke execute on function private.rule_int(jsonb, text, integer, integer) from public, anon, authenticated;
revoke execute on function private.days_in_month(integer, integer) from public, anon, authenticated;
revoke execute on function private.month_occurrence(integer, integer, integer, integer, integer) from public, anon, authenticated;
revoke execute on function private.normalize_rule(jsonb) from public, anon, authenticated;
revoke execute on function private.is_scheduled(jsonb, date) from public, anon, authenticated;
revoke execute on function private.legacy_rule(text, smallint[], smallint[], date) from public, anon, authenticated;
revoke execute on function private.routines_fill_rule() from public, anon, authenticated;
