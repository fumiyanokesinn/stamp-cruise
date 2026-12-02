-- E-063-be: 探検の表（explore.md 5 章）。アプリからは直接読めず書けない。読む道は get_core_state、書く道は apply_explore と open_discovery だけ

-- 生き物のマスタ（assets/content/species-aquaris.json の 5 行）
create table private.species (
  id text primary key,
  planet_id text not null references public.planets (id),
  number integer not null check (number >= 1),
  rarity text not null check (rarity in ('common', 'rare', 'super_rare')),
  display_name text not null,
  description text not null,
  asset text not null,
  unique (planet_id, number)
);

-- 数の置き場。1 行だけ。数を変えるときはこの行を update する migration を足す
create table private.explore_rules (
  id boolean primary key default true check (id),
  required integer not null check (required > 0),
  weight_common integer not null check (weight_common >= 0),
  weight_rare integer not null check (weight_rare >= 0),
  weight_super_rare integer not null check (weight_super_rare >= 0),
  constraint explore_rules_weights_total check (weight_common + weight_rare + weight_super_rare = 100)
);

-- 探検のバー（家族 × 惑星で 1 行。最初の apply_explore で作る）
create table private.explorations (
  family_id uuid not null references public.families (id) on delete cascade,
  planet_id text not null references public.planets (id),
  progress integer not null default 0 check (progress >= 0),
  updated_at timestamptz not null default now(),
  primary key (family_id, planet_id)
);

-- 足した量の記録（report の client_id で二重に足さない）
create table private.explore_steps (
  client_id uuid primary key,
  family_id uuid not null references public.families (id) on delete cascade,
  planet_id text not null references public.planets (id),
  member_id uuid not null,
  amount integer not null check (amount > 0),
  created_at timestamptz not null default now(),
  foreign key (member_id, family_id) references public.members (id, family_id)
);

create index explore_steps_family_id_idx on private.explore_steps (family_id);

-- 発見。species_id は封をした結果（のぞくまでアプリに渡さない）。opened_at が null = 未開封
-- いつでも成り立つ: explore_steps.amount の合計 = explorations.progress + discoveries.cost の合計（家族 × 惑星ごと）
create table private.discoveries (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  planet_id text not null references public.planets (id),
  seq bigint not null,
  species_id text not null references private.species (id),
  cost integer not null check (cost > 0),
  found_by uuid not null,
  source_client_id uuid not null,
  created_at timestamptz not null default now(),
  opened_at timestamptz,
  opened_by uuid,
  open_client_id uuid,
  unique (family_id, seq),
  foreign key (found_by, family_id) references public.members (id, family_id),
  foreign key (opened_by, family_id) references public.members (id, family_id),
  constraint discoveries_opened_consistent check ((opened_at is null) = (opened_by is null))
);

create index discoveries_waiting_idx on private.discoveries (family_id, seq) where opened_at is null;

-- 権限: API から一切見えない（RLS 有効・ポリシーなし・grant なし）----------------

alter table private.species enable row level security;
alter table private.explore_rules enable row level security;
alter table private.explorations enable row level security;
alter table private.explore_steps enable row level security;
alter table private.discoveries enable row level security;

revoke all on table
  private.species,
  private.explore_rules,
  private.explorations,
  private.explore_steps,
  private.discoveries
from public, anon, authenticated;

-- マスタの値（D-538。1 匹に要る量 6・確率 70/25/5）------------------------------

insert into private.explore_rules (id, required, weight_common, weight_rare, weight_super_rare) values
  (true, 6, 70, 25, 5);

insert into private.species (id, planet_id, number, rarity, display_name, description, asset) values
  ('aquaris-fish', 'aquaris', 1, 'common', 'ミルフィン',
   '銀青色の体に、細く光るシアンの筋が一本通っています。泳ぐたびに、筋が水中でちらちらと瞬きます。', 'creature-aquaris-fish'),
  ('aquaris-jellyfish', 'aquaris', 2, 'common', 'ポヤリア',
   '淡いシアン色の半透明の傘に、四つ葉のような輪が浮かんでいます。傘のふちはやわらかく光ります。', 'creature-aquaris-jellyfish'),
  ('aquaris-shrimp', 'aquaris', 3, 'common', 'コハクル',
   'サンゴ色の体は殻が透きとおり、内側を淡い金色の光の筋が走ります。小さな体で岩かげを進みます。', 'creature-aquaris-shrimp'),
  ('aquaris-garden-eel', 'aquaris', 4, 'rare', 'スナニョロ',
   '白地に黒い斑点のある細長い体を、砂から出してゆらゆらと揺らします。斑点は淡く光ります。', 'creature-aquaris-garden-eel'),
  ('aquaris-ray', 'aquaris', 5, 'super_rare', 'アオヒラリ',
   '背に青い結晶のような光る模様があり、広いひれのふちは透けています。ひれを波打たせて、水中をゆったりと進みます。', 'creature-aquaris-ray');
