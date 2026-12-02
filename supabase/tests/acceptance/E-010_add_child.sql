-- E-010-be 受入（QA）条件 4: 子どもの追加 add_child（F-0610）
-- 契約 D-203 (b-1) (backend PM)。seed に依存せず、ファイル内で家族・ユーザーを作る（D-201 (1)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(43);

create schema qa_e010_ac;
grant usage on schema qa_e010_ac to anon, authenticated;

create function qa_e010_ac.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'ok';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlstate || ' ' || sqlerrm || coalesce(' ' || nullif(v_detail, ''), '');
end;
$$;

-- このファイルの家族の行数（ロールに関係なく数える）
create function qa_e010_ac.snap() returns text language sql security definer set search_path = '' as $$
  select format('members=%s/%s/%s',
    (select count(*) from public.members m where m.family_id = 'ac010000-0000-4000-8000-00000000ac0a'),
    (select count(*) from public.members m where m.family_id = 'ac010000-0000-4000-8000-00000000ac0b'),
    (select count(*) from public.members m where m.family_id = 'ac010000-0000-4000-8000-00000000ac0f'));
$$;

create function qa_e010_ac.add(p_family text, p_name text, p_icon text, p_client text) returns text language sql as $$
  select format('select public.add_child(%s, %s, %s, %s)',
    coalesce(quote_literal(p_family) || '::uuid', 'null'), coalesce(quote_literal(p_name), 'null'),
    coalesce(quote_literal(p_icon), 'null'), coalesce(quote_literal(p_client) || '::uuid', 'null'));
$$;

grant execute on all functions in schema qa_e010_ac to anon, authenticated;

create function pg_temp.as_user(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;

-- 準備: 家族 A（大人 a1・a2）、家族 B（大人 b1）、家族 F（大人 2 + 子ども 6 = 8 人）、どの家族にもいない n1
insert into auth.users (id, email) values
  ('ac010100-0000-4000-8000-00000000aca1', 'qa-e010-ac-a1@example.test'),
  ('ac010100-0000-4000-8000-00000000aca2', 'qa-e010-ac-a2@example.test'),
  ('ac010100-0000-4000-8000-00000000acb1', 'qa-e010-ac-b1@example.test'),
  ('ac010100-0000-4000-8000-00000000acf1', 'qa-e010-ac-f1@example.test'),
  ('ac010100-0000-4000-8000-00000000acf2', 'qa-e010-ac-f2@example.test'),
  ('ac010100-0000-4000-8000-00000000acd1', 'qa-e010-ac-n1@example.test');
insert into public.families (id, name) values
  ('ac010000-0000-4000-8000-00000000ac0a', 'QA E-010 ac A'),
  ('ac010000-0000-4000-8000-00000000ac0b', 'QA E-010 ac B'),
  ('ac010000-0000-4000-8000-00000000ac0f', 'QA E-010 ac Full');
insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('ac010200-0000-4000-8000-00000000aca1', 'ac010000-0000-4000-8000-00000000ac0a', 'ac010100-0000-4000-8000-00000000aca1', 'パパ', 'preset1', 'adult'),
  ('ac010200-0000-4000-8000-00000000aca2', 'ac010000-0000-4000-8000-00000000ac0a', 'ac010100-0000-4000-8000-00000000aca2', 'ママ', 'preset2', 'adult'),
  ('ac010200-0000-4000-8000-00000000acb1', 'ac010000-0000-4000-8000-00000000ac0b', 'ac010100-0000-4000-8000-00000000acb1', 'よそ', 'preset1', 'adult'),
  ('ac010200-0000-4000-8000-00000000acf1', 'ac010000-0000-4000-8000-00000000ac0f', 'ac010100-0000-4000-8000-00000000acf1', 'F1', 'preset1', 'adult'),
  ('ac010200-0000-4000-8000-00000000acf2', 'ac010000-0000-4000-8000-00000000ac0f', 'ac010100-0000-4000-8000-00000000acf2', 'F2', 'preset2', 'adult');
insert into public.members (family_id, display_name, icon, role)
select 'ac010000-0000-4000-8000-00000000ac0f', 'Fc' || i, 'preset3', 'child' from generate_series(1, 6) i;

select is(qa_e010_ac.snap(), 'members=2/1/8', 'setup: family A has 2, B has 1, Full has 8 members');

-- 正常系: 家族の大人が追加する -----------------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000aca1');
set local role authenticated;
select set_config('t.c1', (public.add_child('ac010000-0000-4000-8000-00000000ac0a', '　はると ', 'preset3',
  'ac010400-0000-4000-8000-0000000000c1'))::text, true);
select is(current_setting('t.c1')::jsonb ->> 'outcome', 'created', 'AC4: adult adds a child (created)');
select set_config('t.kid', current_setting('t.c1')::jsonb -> 'member' ->> 'id', true);
select is(current_setting('t.c1')::jsonb -> 'member' ->> 'role', 'child', 'AC4: returned member role is child');
select ok((current_setting('t.c1')::jsonb -> 'member' -> 'user_id') = 'null'::jsonb, 'AC4: returned member user_id is null');
select is(current_setting('t.c1')::jsonb -> 'member' ->> 'display_name', 'はると', 'AC4: display name is stored trimmed');
select is(current_setting('t.c1')::jsonb -> 'member' ->> 'family_id', 'ac010000-0000-4000-8000-00000000ac0a', 'AC4: child belongs to the family');
-- 呼んだ大人から読める行も同じ
select is((select role || '/' || coalesce(user_id::text, 'null') || '/' || display_name || '/' || icon
           from public.members where id = current_setting('t.kid')::uuid), 'child/null/はると/preset3', 'AC4: the members row is child, user_id null');
reset role;
select is(qa_e010_ac.snap(), 'members=3/1/8', 'AC4: exactly one row was added to family A');

-- 子どもを担当者として押印できる（E-002 の stamp） ---------------------------------
insert into public.routines (id, family_id, title, icon, sort_order) values
  ('ac010300-0000-4000-8000-00000000ac01', 'ac010000-0000-4000-8000-00000000ac0a', 'QA kid r', 'book', 1);
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('ac010000-0000-4000-8000-00000000ac0a', 'ac010300-0000-4000-8000-00000000ac01', current_setting('t.kid')::uuid);
-- E-012-be-1: 押される子どもが全達成にならないよう、まだ押さない今日のやることを足す
insert into public.routines (id, family_id, title, icon, sort_order) values
  ('ac010300-0000-4000-8000-00000000ac02', 'ac010000-0000-4000-8000-00000000ac0a', 'QA kid r unstamped', 'book', 2);
insert into public.routine_assignees (family_id, routine_id, member_id) values
  ('ac010000-0000-4000-8000-00000000ac0a', 'ac010300-0000-4000-8000-00000000ac02', current_setting('t.kid')::uuid);
select pg_temp.as_user('ac010100-0000-4000-8000-00000000aca2');
set local role authenticated;
select set_config('t.s', (public.stamp('ac010300-0000-4000-8000-00000000ac01', current_setting('t.kid')::uuid,
  public.family_today('ac010000-0000-4000-8000-00000000ac0a', now()), gen_random_uuid()))::text, true);
select is(current_setting('t.s')::jsonb ->> 'outcome', 'created', 'AC4: the other adult stamps for the new child (created)');
select is(current_setting('t.s')::jsonb -> 'stamp' ->> 'member_id', current_setting('t.kid'), 'AC4: the stamp is for the child');
select is(current_setting('t.s')::jsonb ->> 'energy_balance', '1', 'AC4: balance increased by 1');
reset role;

-- 再送 ----------------------------------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000aca1');
set local role authenticated;
select set_config('t.c2', (public.add_child('ac010000-0000-4000-8000-00000000ac0a', '　はると ', 'preset3',
  'ac010400-0000-4000-8000-0000000000c1'))::text, true);
select is(current_setting('t.c2')::jsonb ->> 'outcome', 'replayed', 'AC4: resend with the same client_id is replayed');
select is(current_setting('t.c2')::jsonb -> 'member', current_setting('t.c1')::jsonb -> 'member', 'AC4: replay returns the same child');
-- もう一人の大人からの同じ再送も同じ子ども
select pg_temp.as_user('ac010100-0000-4000-8000-00000000aca2');
select is((public.add_child('ac010000-0000-4000-8000-00000000ac0a', 'はると', 'preset3',
  'ac010400-0000-4000-8000-0000000000c1')) -> 'member' ->> 'id', current_setting('t.kid'), 'AC4: replay from the other adult returns the same child');
-- 同じ client_id で別の名前・アイコン
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'ゆい', 'preset3', 'ac010400-0000-4000-8000-0000000000c1')),
  'SC003 client_id_conflict', 'AC4: same client_id with another name is client_id_conflict');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'はると', 'preset4', 'ac010400-0000-4000-8000-0000000000c1')),
  'SC003 client_id_conflict', 'AC4: same client_id with another icon is client_id_conflict');
reset role;
select is(qa_e010_ac.snap(), 'members=3/1/8', 'AC4: replays and conflicts wrote nothing');

-- 別家族・どの家族にもいない人・anon は追加できない ------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000acb1');
set local role authenticated;
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'しんにゅう', 'preset5', 'ac010400-0000-4000-8000-0000000000c9')),
  '42501 not_family_member', 'AC4: an adult of another family cannot add to family A');
-- 別家族の人が A の子どもの client_id で再送しても A の子どもは返らない
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'はると', 'preset3', 'ac010400-0000-4000-8000-0000000000c1')),
  '42501 not_family_member', 'AC4: another family cannot replay family A''s client_id');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-0000000000ff', 'しんにゅう', 'preset5', 'ac010400-0000-4000-8000-0000000000c9')),
  '42501 not_family_member', 'AC4: a family that does not exist is not_family_member');
select pg_temp.as_user('ac010100-0000-4000-8000-00000000acd1');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'しんにゅう', 'preset5', 'ac010400-0000-4000-8000-0000000000c9')),
  '42501 not_family_member', 'AC4: a signed-in user in no family cannot add');
reset role;
select set_config('request.jwt.claims', '', true);
set local role anon;
select matches(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'しんにゅう', 'preset5', 'ac010400-0000-4000-8000-0000000000c9')),
  '^42501 permission denied', 'AC4: anon cannot execute add_child (permission denied)');
reset role;
select is(qa_e010_ac.snap(), 'members=3/1/8', 'AC4: refused callers wrote nothing');

-- 値の不正・重複・上限 -------------------------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000aca1');
set local role authenticated;
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'こども１２３４５６７８', 'preset5', gen_random_uuid()::text)),
  'SC011 invalid_value display_name', 'AC4: 11-char name is invalid');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', E' 　\t', 'preset5', gen_random_uuid()::text)),
  'SC011 invalid_value display_name', 'AC4: blank name is invalid');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'ゆい', 'preset0', gen_random_uuid()::text)),
  'SC011 invalid_value icon', 'AC4: icon preset0 is invalid');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'ゆい', 'figure.walk', gen_random_uuid()::text)),
  'SC011 invalid_value icon', 'AC4: a non-preset icon is invalid');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', ' はると　', 'preset6', gen_random_uuid()::text)),
  'SC012 duplicate_display_name', 'AC4: the same name as an existing child (after trimming) is duplicate');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', 'ママ', 'preset6', gen_random_uuid()::text)),
  'SC012 duplicate_display_name', 'AC4: the same name as an adult is duplicate');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0a', null, 'preset6', gen_random_uuid()::text)),
  '22023 invalid_argument', 'AC4: a null argument is invalid_argument');
-- 別家族の名前とは重複にならない
select is((public.add_child('ac010000-0000-4000-8000-00000000ac0a', 'よそ', 'preset6', gen_random_uuid())) ->> 'outcome', 'created',
  'AC4: a name used only in another family is accepted');
-- 10 文字ちょうどは通る
select is((public.add_child('ac010000-0000-4000-8000-00000000ac0a', 'こども１２３４５６７', 'preset8', gen_random_uuid())) ->> 'outcome', 'created',
  'AC4: a 10-char name is accepted');
reset role;
select is(qa_e010_ac.snap(), 'members=5/1/8', 'AC4: only the two valid calls added rows');

-- 上限 8 人（大人・子ども合わせて） -------------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000acf1');
set local role authenticated;
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0f', 'きゅうにんめ', 'preset4', gen_random_uuid()::text)),
  'SC010 member_limit', 'AC4: the 9th member of a family of 8 is member_limit');
reset role;
select is(qa_e010_ac.snap(), 'members=5/1/8', 'AC4: member_limit wrote nothing');
-- 7 人の家族には 8 人目まで入る（1 人消して確かめる）
delete from public.members where family_id = 'ac010000-0000-4000-8000-00000000ac0f' and display_name = 'Fc6';
set local role authenticated;
select is((public.add_child('ac010000-0000-4000-8000-00000000ac0f', 'はちにんめ', 'preset4', gen_random_uuid())) ->> 'outcome', 'created',
  'AC4: the 8th member is accepted');
select is(qa_e010_ac.err(qa_e010_ac.add('ac010000-0000-4000-8000-00000000ac0f', 'きゅうにんめ', 'preset4', gen_random_uuid()::text)),
  'SC010 member_limit', 'AC4: after reaching 8 the next one is member_limit');
reset role;
select is(qa_e010_ac.snap(), 'members=5/1/8', 'AC4: Full family has 8 members');

-- 子どもは user_id を持たない（ログインできる人は増えない） -----------------------------
select is((select count(*)::int from public.members where family_id = 'ac010000-0000-4000-8000-00000000ac0a' and role = 'child' and user_id is not null),
  0, 'AC4: no child has a user_id');
select is((select count(*)::int from public.members where family_id = 'ac010000-0000-4000-8000-00000000ac0a' and role = 'adult'),
  2, 'AC4: adding children did not add adults');

-- 権限と関数の性質 ------------------------------------------------------------------
select ok(has_function_privilege('authenticated', 'public.add_child(uuid, text, text, uuid)', 'execute'), 'AC4: authenticated can execute add_child');
select ok(not has_function_privilege('anon', 'public.add_child(uuid, text, text, uuid)', 'execute'), 'AC4: anon cannot execute add_child');
select ok((select p.prosecdef and p.proconfig::text like '%search_path=%' from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname = 'add_child'), 'AC4: add_child is security definer with search_path');

select * from finish();
rollback;
