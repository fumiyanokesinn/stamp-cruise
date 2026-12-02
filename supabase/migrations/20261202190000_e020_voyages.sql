-- E-020-be-1: 航行の表・惑星のマスタ・内部の関数・初期状態（契約は D-209 (backend PM)。根拠は D-037・D-045・D-079・D-130・D-131・D-148）
-- 航行の台帳: 進捗へ移す＝reason 'voyage'（額はマイナス）、進捗から戻す＝'voyage_return'（額はプラス）。ref_id はどちらも航路の id

-- テーブル -------------------------------------------------------------------

create table public.nebulae (
  id text primary key,
  number integer not null unique check (number >= 1),
  name text not null
);

-- unlock_after: その惑星の初回探索が済むと解放される（null は最初から解放）。04・05 は available false でずっと解放されない
create table public.planets (
  id text primary key,
  nebula_id text not null references public.nebulae (id),
  number integer not null check (number between 1 and 5),
  available boolean not null,
  name text,
  prefix text,
  required_energy integer check (required_energy > 0),
  explore_cost integer check (explore_cost >= 0),
  description text,
  unlock_after text references public.planets (id),
  unique (nebula_id, number),
  constraint planets_available_has_values check (
    not available
    or (name is not null and prefix is not null and required_energy is not null
        and explore_cost is not null and description is not null)
  )
);

-- 航路は家族×惑星で 1 行。進捗は 0〜required。arrived は progress = required かつ arrived_at あり
create table public.voyages (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  planet_id text not null references public.planets (id),
  progress integer not null default 0 check (progress >= 0),
  required integer not null check (required > 0),
  status text not null default 'traveling' check (status in ('traveling', 'arrived')),
  arrived_at timestamptz,
  explored_at timestamptz,
  created_at timestamptz not null default now(),
  constraint voyages_family_planet_key unique (family_id, planet_id),
  constraint voyages_id_family_key unique (id, family_id),
  constraint voyages_progress_within_required check (progress <= required),
  constraint voyages_arrived_consistent check (
    (status = 'arrived' and progress = required and arrived_at is not null)
    or (status = 'traveling' and progress < required and arrived_at is null)
  ),
  constraint voyages_explored_after_arrival check (explored_at is null or status = 'arrived')
);

create index voyages_family_id_idx on public.voyages (family_id);

-- 目的地。null＝目的地なし。(current_voyage_id, family_id) で同じ家族の航路に固定する
alter table public.family_state
  add column current_voyage_id uuid,
  add constraint family_state_current_voyage_fkey
    foreign key (current_voyage_id, family_id) references public.voyages (id, family_id)
    on delete set null (current_voyage_id);

-- 受け付けた目的地の操作（unchanged も）。planet_id が null は目的地を外す操作。API から見えない
create table private.destination_requests (
  client_id uuid primary key,
  family_id uuid not null references public.families (id) on delete cascade,
  planet_id text references public.planets (id),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  foreign key (created_by, family_id) references public.members (id, family_id)
);

-- マスタの値（D-124 (1)・D-130。値を変えるときは追記の migration で更新する）----------------

insert into public.nebulae (id, number, name) values
  ('aquaris-nebula', 1, 'アクアリス星雲');

insert into public.planets
  (id, nebula_id, number, available, name, prefix, required_energy, explore_cost, description, unlock_after)
values
  ('aquaris', 'aquaris-nebula', 1, true, 'アクアリス星', 'aquaris', 5, 5,
   '浅い海の明るい星。どんな生き物がいるかな？', null),
  ('sangorum', 'aquaris-nebula', 2, true, 'サンゴルム星', 'sangorum', 30, 5,
   '色とりどりのサンゴの星。どんな生き物がいるかな？', 'aquaris'),
  ('bubbleleaf', 'aquaris-nebula', 3, true, 'バブルリーフ星', 'bubbleleaf', 50, 5,
   '泡がふわふわ浮かぶ星。どんな生き物がいるかな？', 'aquaris'),
  ('locked-04', 'aquaris-nebula', 4, false, null, null, null, null, null, null),
  ('locked-05', 'aquaris-nebula', 5, false, null, null, null, null, null, null);

-- 内部の関数 -----------------------------------------------------------------
-- どれも呼び手が family_state を FOR UPDATE 済みであること（start_first_voyage と mark_first_explored は自分でも取る）

-- 惑星が解放されているか。available でなければ false。unlock_after の惑星の explored_at から毎回決める
create function private.planet_unlocked(p_family_id uuid, p_planet_id text) returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(
    (
      select p.available
        and (
          p.unlock_after is null
          or exists (
            select 1
            from public.voyages v
            where v.family_id = p_family_id
              and v.planet_id = p.unlock_after
              and v.explored_at is not null
          )
        )
      from public.planets p
      where p.id = p_planet_id
    ),
    false
  );
$$;

-- 01 の航路が無ければ 0/5 で作って目的地にする。あれば何もしない。残高は変えない
create function private.start_first_voyage(p_family_id uuid) returns void
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_voyage_id uuid;
begin
  perform 1 from public.family_state s where s.family_id = p_family_id for update;

  if exists (
    select 1 from public.voyages v where v.family_id = p_family_id and v.planet_id = 'aquaris'
  ) then
    return;
  end if;

  insert into public.voyages (family_id, planet_id, progress, required)
  select p_family_id, p.id, 0, p.required_energy
  from public.planets p
  where p.id = 'aquaris'
  returning id into v_voyage_id;

  update public.family_state s
  set current_voyage_id = v_voyage_id, updated_at = now()
  where s.family_id = p_family_id;
end;
$$;

-- 今の目的地へ、入った額 p_amount だけを進捗へ移す（stamp と seed の補助関数が使う）。
-- 移す額 = min(p_amount, required − progress)。前からあった残高は移さない。満ちたら到着にして目的地を外す（余りは残高に残る）
-- 戻り値: {"moved": 移した額, "arrived_planet_id": 到着した惑星か null}
create function private.advance_voyage(p_family_id uuid, p_amount integer) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_current_id uuid;
  v_voyage public.voyages;
  v_moved integer;
begin
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('moved', 0, 'arrived_planet_id', null::text);
  end if;

  select s.current_voyage_id into v_current_id
  from public.family_state s
  where s.family_id = p_family_id;

  if v_current_id is null then
    return jsonb_build_object('moved', 0, 'arrived_planet_id', null::text);
  end if;

  select * into v_voyage
  from public.voyages v
  where v.id = v_current_id and v.family_id = p_family_id and v.status = 'traveling'
  for update;

  if not found then
    return jsonb_build_object('moved', 0, 'arrived_planet_id', null::text);
  end if;

  v_moved := least(p_amount, v_voyage.required - v_voyage.progress);

  if v_moved <= 0 then
    return jsonb_build_object('moved', 0, 'arrived_planet_id', null::text);
  end if;

  perform private.post_energy(p_family_id, -v_moved, 'voyage', v_voyage.id);

  if v_voyage.progress + v_moved >= v_voyage.required then
    update public.voyages v
    set progress = v.required, status = 'arrived', arrived_at = now()
    where v.id = v_voyage.id;

    update public.family_state s
    set current_voyage_id = null, updated_at = now()
    where s.family_id = p_family_id;

    return jsonb_build_object('moved', v_moved, 'arrived_planet_id', v_voyage.planet_id);
  end if;

  update public.voyages v
  set progress = v.progress + v_moved
  where v.id = v_voyage.id;

  return jsonb_build_object('moved', v_moved, 'arrived_planet_id', null::text);
end;
$$;

-- 台帳から p_amount を引く。残高 → 今の目的地の進捗の順。足りない分は引かない（D-045。残高は 0 未満にしない）。
-- 進捗から引くときは、先に 'voyage_return' の +x、次に p_reason の −x（残高の分と進捗の分を 1 行にまとめる）。
-- 減らしてよい航路は family_state.current_voyage_id の 1 行だけ。到着済みは減らさない
-- 戻り値: {"removed": 実際に引けた額, "from_progress": そのうち進捗から引いた額}
create function private.withdraw_energy(
  p_family_id uuid,
  p_amount integer,
  p_reason text,
  p_ref_id uuid
) returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_balance integer;
  v_current_id uuid;
  v_voyage public.voyages;
  v_from_balance integer;
  v_from_progress integer := 0;
begin
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('removed', 0, 'from_progress', 0);
  end if;

  select s.energy_balance, s.current_voyage_id into v_balance, v_current_id
  from public.family_state s
  where s.family_id = p_family_id;

  v_from_balance := greatest(least(p_amount, v_balance), 0);

  if p_amount > v_from_balance and v_current_id is not null then
    select * into v_voyage
    from public.voyages v
    where v.id = v_current_id and v.family_id = p_family_id and v.status = 'traveling'
    for update;

    if found then
      v_from_progress := least(p_amount - v_from_balance, v_voyage.progress);
    end if;
  end if;

  if v_from_progress > 0 then
    perform private.post_energy(p_family_id, v_from_progress, 'voyage_return', v_voyage.id);

    update public.voyages v
    set progress = v.progress - v_from_progress
    where v.id = v_voyage.id;
  end if;

  perform private.post_energy(p_family_id, -(v_from_balance + v_from_progress), p_reason, p_ref_id);

  return jsonb_build_object('removed', v_from_balance + v_from_progress, 'from_progress', v_from_progress);
end;
$$;

-- 初回探索を航行側に伝える（E-021-be の explore が呼ぶ）。初めて伝えたら explored_at を入れて true、2 回目は false、未到着なら SC034。
-- 目的地は自動で決めない
create function private.mark_first_explored(p_family_id uuid, p_planet_id text) returns boolean
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_voyage public.voyages;
begin
  perform 1 from public.family_state s where s.family_id = p_family_id for update;

  select * into v_voyage
  from public.voyages v
  where v.family_id = p_family_id and v.planet_id = p_planet_id
  for update;

  if not found or v_voyage.status <> 'arrived' then
    raise exception using errcode = 'SC034', message = 'not_arrived';
  end if;

  if v_voyage.explored_at is not null then
    return false;
  end if;

  update public.voyages v set explored_at = now() where v.id = v_voyage.id;
  return true;
end;
$$;

-- 権限 -----------------------------------------------------------------------

revoke execute on function private.planet_unlocked(uuid, text) from public, anon, authenticated;
revoke execute on function private.start_first_voyage(uuid) from public, anon, authenticated;
revoke execute on function private.advance_voyage(uuid, integer) from public, anon, authenticated;
revoke execute on function private.withdraw_energy(uuid, integer, text, uuid) from public, anon, authenticated;
revoke execute on function private.mark_first_explored(uuid, text) from public, anon, authenticated;

alter table public.nebulae enable row level security;
alter table public.planets enable row level security;
alter table public.voyages enable row level security;
alter table private.destination_requests enable row level security;

-- マスタ: authenticated が読める。anon は読めない。書き込みは拒否
revoke all on table public.nebulae, public.planets from public, anon, authenticated;
grant select on table public.nebulae, public.planets to authenticated;

create policy nebulae_select_all on public.nebulae
  for select to authenticated using (true);
create policy planets_select_all on public.planets
  for select to authenticated using (true);

-- 航路: 自分の家族だけ読める。書き込みは RPC だけ
revoke insert, update, delete, truncate, references, trigger, maintain on table public.voyages
from anon, authenticated;
grant select on table public.voyages to anon, authenticated;

create policy voyages_select_own on public.voyages
  for select to authenticated using (public.is_family_member(family_id));

revoke all on table private.destination_requests from public, anon, authenticated;

-- setup_fixed_family の置き換え（D-209 (i)）------------------------------------
-- 20261202100000 の本体のまま。足したのは家族を作った後の start_first_voyage の 1 行だけ

create or replace function public.setup_fixed_family(
  p_family_name text,
  p_adult1_user_id uuid,
  p_adult1_display_name text,
  p_adult1_icon text,
  p_adult2_user_id uuid,
  p_adult2_display_name text,
  p_adult2_icon text
) returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  -- 前後の空白（半角・全角スペース、タブ、改行）
  c_trim constant text := '^[ \t\r\n　]+|[ \t\r\n　]+$';
  v_family_name text;
  v_name1 text;
  v_name2 text;
  v_m1 public.members;
  v_m2 public.members;
  v_family_id uuid;
  v_member1_id uuid;
  v_member2_id uuid;
  v_at timestamptz;
begin
  -- (1) 呼び手（security definer の中の current_user は所有者になるので使わない）
  if coalesce(current_setting('role', true), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'not_service_role';
  end if;

  -- (2) 引数
  if p_family_name is null
    or p_adult1_user_id is null or p_adult1_display_name is null or p_adult1_icon is null
    or p_adult2_user_id is null or p_adult2_display_name is null or p_adult2_icon is null
    or p_adult1_user_id = p_adult2_user_id then
    raise exception using errcode = '22023', message = 'invalid_argument';
  end if;

  -- (3) 値の検査（detail は family_name → display_name → icon の順で最初の 1 つ）
  v_family_name := regexp_replace(p_family_name, c_trim, '', 'g');
  v_name1 := regexp_replace(p_adult1_display_name, c_trim, '', 'g');
  v_name2 := regexp_replace(p_adult2_display_name, c_trim, '', 'g');

  if char_length(v_family_name) not between 1 and 20 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'family_name';
  end if;
  if char_length(v_name1) not between 1 and 10 or char_length(v_name2) not between 1 and 10 then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'display_name';
  end if;
  if p_adult1_icon !~ '^preset[1-8]$' or p_adult2_icon !~ '^preset[1-8]$' then
    raise exception using errcode = 'SC011', message = 'invalid_value', detail = 'icon';
  end if;

  if v_name1 = v_name2 then
    raise exception using errcode = 'SC012', message = 'duplicate_display_name';
  end if;

  -- (4) auth.users に無い id
  if not exists (select 1 from auth.users u where u.id = p_adult1_user_id)
    or not exists (select 1 from auth.users u where u.id = p_adult2_user_id) then
    raise exception using errcode = 'SC014', message = 'unknown_user';
  end if;

  -- (5) 直列化
  perform pg_advisory_xact_lock(hashtext('setup_fixed_family'));

  -- (6) 再送: 2 人とも同じ家族の大人で、固定順（created_at, id）で大人 1 が大人 2 より前
  -- 家族名・表示名・アイコンは比べない（E-016 で変えた後に手順を再実行しても同じ id を返す）
  select * into v_m1 from public.members m where m.user_id = p_adult1_user_id;
  select * into v_m2 from public.members m where m.user_id = p_adult2_user_id;

  if v_m1.id is not null
    and v_m2.id is not null
    and v_m1.family_id = v_m2.family_id
    and v_m1.role = 'adult'
    and v_m2.role = 'adult'
    and (v_m1.created_at, v_m1.id) < (v_m2.created_at, v_m2.id) then
    return jsonb_build_object(
      'outcome', 'replayed',
      'family_id', v_m1.family_id,
      'member_ids', jsonb_build_array(v_m1.id, v_m2.id)
    );
  end if;

  if v_m1.id is not null or v_m2.id is not null then
    raise exception using errcode = 'SC013', message = 'already_in_family';
  end if;

  -- (7) 作成（timezone・day_start_hour は列の既定値。family_state は trigger が残高 0 で作る）
  insert into public.families (name)
  values (v_family_name)
  returning id into v_family_id;

  perform private.start_first_voyage(v_family_id);

  v_at := clock_timestamp();

  insert into public.members (family_id, user_id, display_name, icon, role, created_at)
  values (v_family_id, p_adult1_user_id, v_name1, p_adult1_icon, 'adult', v_at)
  returning id into v_member1_id;

  insert into public.members (family_id, user_id, display_name, icon, role, created_at)
  values (v_family_id, p_adult2_user_id, v_name2, p_adult2_icon, 'adult', v_at + interval '1 millisecond')
  returning id into v_member2_id;

  return jsonb_build_object(
    'outcome', 'created',
    'family_id', v_family_id,
    'member_ids', jsonb_build_array(v_member1_id, v_member2_id)
  );
end;
$$;

-- 権限: service_role だけ（20261202100000 と同じ）
revoke execute on function public.setup_fixed_family(text, uuid, text, text, uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.setup_fixed_family(text, uuid, text, text, uuid, text, text)
  to service_role;

-- この migration の時点にある全家族に 01 への航行を作る（D-209 (i)。既にある家族の残高は残高のまま）
do $$
declare
  v_family_id uuid;
begin
  for v_family_id in select f.id from public.families f order by f.created_at, f.id loop
    perform private.start_first_voyage(v_family_id);
  end loop;
end;
$$;
