-- E-010-be 受入（QA）条件 2: 固定の家族を用意する関数 setup_fixed_family（F-0622）
-- 契約 D-203 (a) (backend PM)。seed に依存せず、ファイル内で auth.users を作る（D-201 (1)）。
-- 「何も書かない」は、このファイルの利用者・家族名の接頭辞に絞った行数で確かめる（共有スタックで他の worktree の行が見えても揺れない）
begin;
create extension if not exists pgtap with schema extensions;
select plan(54);

create schema qa_e010_sf;
grant usage on schema qa_e010_sf to anon, authenticated, service_role;

-- 呼んだロールの権限で SQL を流し、エラーなら 'SQLSTATE message[ detail]'、成功なら 'ok' を返す
create function qa_e010_sf.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'ok';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlstate || ' ' || sqlerrm || coalesce(' ' || nullif(v_detail, ''), '');
end;
$$;

-- このファイルの利用者・家族に絞った行数（ロールに関係なく数える）
create function qa_e010_sf.snap() returns text language sql security definer set search_path = '' as $$
  select format('families=%s state=%s members=%s ledger=%s',
    (select count(*) from public.families f where f.name like 'QA E-010 sf%'),
    (select count(*) from public.family_state s join public.families f on f.id = s.family_id where f.name like 'QA E-010 sf%'),
    (select count(*) from public.members m where m.user_id::text like 'ac010100-%'),
    (select count(*) from public.energy_ledger l join public.families f on f.id = l.family_id where f.name like 'QA E-010 sf%'));
$$;

-- 呼び出しの SQL を組む（引数は全部文字列で渡す）
create function qa_e010_sf.call(p_name text, p_u1 text, p_n1 text, p_i1 text, p_u2 text, p_n2 text, p_i2 text)
returns text language sql as $$
  select format('select public.setup_fixed_family(%s, %s, %s, %s, %s, %s, %s)',
    coalesce(quote_literal(p_name), 'null'),
    coalesce(quote_literal(p_u1) || '::uuid', 'null'), coalesce(quote_literal(p_n1), 'null'), coalesce(quote_literal(p_i1), 'null'),
    coalesce(quote_literal(p_u2) || '::uuid', 'null'), coalesce(quote_literal(p_n2), 'null'), coalesce(quote_literal(p_i2), 'null'));
$$;

grant execute on all functions in schema qa_e010_sf to anon, authenticated, service_role;

-- 準備: auth.users（u1・u2 は新しい家族、u3 は既存の別家族の大人、u4・u5 は未所属、ghost は auth.users に無い）
insert into auth.users (id, email) values
  ('ac010100-0000-4000-8000-0000000000a1', 'qa-e010-sf-a1@example.test'),
  ('ac010100-0000-4000-8000-0000000000a2', 'qa-e010-sf-a2@example.test'),
  ('ac010100-0000-4000-8000-0000000000a3', 'qa-e010-sf-a3@example.test'),
  ('ac010100-0000-4000-8000-0000000000a4', 'qa-e010-sf-a4@example.test'),
  ('ac010100-0000-4000-8000-0000000000a5', 'qa-e010-sf-a5@example.test');
insert into public.families (id, name) values ('ac010000-0000-4000-8000-0000000000f3', 'QA E-010 sf existing');
insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('ac010200-0000-4000-8000-0000000000a3', 'ac010000-0000-4000-8000-0000000000f3',
   'ac010100-0000-4000-8000-0000000000a3', 'existing', 'preset1', 'adult');

select set_config('t.ok_call', qa_e010_sf.call(' 　QA E-010 sf わが家　', 'ac010100-0000-4000-8000-0000000000a1', ' パパ　',
  'preset1', 'ac010100-0000-4000-8000-0000000000a2', E'\tママ\n', 'preset2'), true);

-- 引数で timezone・day_start_hour を指定できない（引数は 7 つで、それらしい名前が無い） --------
select is((select p.pronargs::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname = 'setup_fixed_family'), 7, 'AC2: setup_fixed_family takes exactly 7 arguments');
select ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace, unnest(p.proargnames) a
           where n.nspname = 'public' and p.proname = 'setup_fixed_family' and (a ilike '%zone%' or a ilike '%hour%' or a ilike '%start%')),
  'AC2: no timezone / day_start_hour argument');
select ok((select p.prosecdef from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname = 'setup_fixed_family'), 'AC2: setup_fixed_family is security definer');
select ok((select p.proconfig::text like '%search_path=%' from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname = 'setup_fixed_family'), 'AC2: setup_fixed_family sets search_path');

select set_config('t.snap0', qa_e010_sf.snap(), true);

-- service_role 以外は実行できない -------------------------------------------------
set local role anon;
select matches(qa_e010_sf.err(current_setting('t.ok_call')), '^42501 ', 'AC2: anon cannot execute (42501)');
reset role;
select set_config('request.jwt.claims', json_build_object('sub', 'ac010100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select matches(qa_e010_sf.err(current_setting('t.ok_call')), '^42501 ', 'AC2: authenticated (one of the two adults) cannot execute (42501)');
-- authenticated が JWT の role を service_role に偽っても通らない
select set_config('request.jwt.claims', json_build_object('sub', 'ac010100-0000-4000-8000-0000000000a1', 'role', 'service_role')::text, true);
select matches(qa_e010_sf.err(current_setting('t.ok_call')), '^42501 ', 'AC2: authenticated with a forged service_role claim cannot execute (42501)');
reset role;
select set_config('request.jwt.claims', '', true);
-- set role をしない postgres（関数の中の判定 (1)）
select is(qa_e010_sf.err(current_setting('t.ok_call')), '42501 not_service_role', 'AC2: caller that is not service_role is refused inside (not_service_role)');
select is(qa_e010_sf.snap(), current_setting('t.snap0'), 'AC2: refused callers wrote nothing');

-- 作成 ----------------------------------------------------------------------
set local role service_role;
select set_config('t.r', (public.setup_fixed_family(' 　QA E-010 sf わが家　', 'ac010100-0000-4000-8000-0000000000a1', ' パパ　',
  'preset1', 'ac010100-0000-4000-8000-0000000000a2', E'\tママ\n', 'preset2'))::text, true);
reset role;
select is(current_setting('t.r')::jsonb ->> 'outcome', 'created', 'AC2: first call returns created');
select set_config('t.fam', current_setting('t.r')::jsonb ->> 'family_id', true);
select is(jsonb_array_length(current_setting('t.r')::jsonb -> 'member_ids'), 2, 'AC2: returns two member ids');

select is((select count(*)::int from public.families where id = current_setting('t.fam')::uuid), 1, 'AC2: one families row');
select is((select name from public.families where id = current_setting('t.fam')::uuid), 'QA E-010 sf わが家', 'AC2: family name is stored trimmed');
select is((select timezone from public.families where id = current_setting('t.fam')::uuid), 'Asia/Tokyo', 'AC2: timezone is Asia/Tokyo');
select is((select day_start_hour::int from public.families where id = current_setting('t.fam')::uuid), 4, 'AC2: day_start_hour is 4');
select is((select count(*)::int from public.family_state where family_id = current_setting('t.fam')::uuid), 1, 'AC2: one family_state row');
select is((select energy_balance from public.family_state where family_id = current_setting('t.fam')::uuid), 0, 'AC2: balance is 0');
select is((select coalesce(sum(amount), 0)::int from public.energy_ledger where family_id = current_setting('t.fam')::uuid),
  (select energy_balance from public.family_state where family_id = current_setting('t.fam')::uuid), 'AC2: balance equals the ledger sum');
select is((select count(*)::int from public.members where family_id = current_setting('t.fam')::uuid), 2, 'AC2: two members rows');
select is((select array_agg(user_id::text order by created_at, id) from public.members where family_id = current_setting('t.fam')::uuid),
  array['ac010100-0000-4000-8000-0000000000a1', 'ac010100-0000-4000-8000-0000000000a2'], 'AC2: user_ids in the given order (created_at, id)');
select is((select array_agg(id::text order by created_at, id) from public.members where family_id = current_setting('t.fam')::uuid),
  array(select jsonb_array_elements_text(current_setting('t.r')::jsonb -> 'member_ids')), 'AC2: returned member ids are the rows in the given order');
select is((select array_agg(role order by created_at, id) from public.members where family_id = current_setting('t.fam')::uuid),
  array['adult', 'adult'], 'AC2: both are adults');
select is((select array_agg(display_name || '/' || icon order by created_at, id) from public.members where family_id = current_setting('t.fam')::uuid),
  array['パパ/preset1', 'ママ/preset2'], 'AC2: display names (trimmed) and icons');
select set_config('t.snap1', qa_e010_sf.snap(), true);
select is(current_setting('t.snap1'), 'families=2 state=2 members=3 ledger=0', 'AC2: exactly one family, one state and two members were added');

-- 再実行 --------------------------------------------------------------------
set local role service_role;
select set_config('t.r2', (public.setup_fixed_family(' 　QA E-010 sf わが家　', 'ac010100-0000-4000-8000-0000000000a1', ' パパ　',
  'preset1', 'ac010100-0000-4000-8000-0000000000a2', E'\tママ\n', 'preset2'))::text, true);
reset role;
select is(current_setting('t.r2')::jsonb ->> 'outcome', 'replayed', 'AC2: same arguments again returns replayed');
select is(current_setting('t.r2')::jsonb -> 'family_id', current_setting('t.r')::jsonb -> 'family_id', 'AC2: replay returns the same family id');
select is(current_setting('t.r2')::jsonb -> 'member_ids', current_setting('t.r')::jsonb -> 'member_ids', 'AC2: replay returns the same member ids');
select is(qa_e010_sf.snap(), current_setting('t.snap1'), 'AC2: replay changes no row counts');

-- 名前・アイコンを変えた後の再実行も同じ id（D-203 (a) (6)） -----------------------
update public.members set display_name = 'おとうさん' where user_id = 'ac010100-0000-4000-8000-0000000000a1';
set local role service_role;
select set_config('t.r3', (public.setup_fixed_family('QA E-010 sf わが家', 'ac010100-0000-4000-8000-0000000000a1', 'パパ',
  'preset1', 'ac010100-0000-4000-8000-0000000000a2', 'ママ', 'preset2'))::text, true);
reset role;
select is(current_setting('t.r3')::jsonb - 'outcome', current_setting('t.r')::jsonb - 'outcome', 'AC2: replay after a rename returns the same ids');
select is((select display_name from public.members where user_id = 'ac010100-0000-4000-8000-0000000000a1'), 'おとうさん',
  'AC2: replay does not overwrite the renamed display name');
select is(qa_e010_sf.snap(), current_setting('t.snap1'), 'AC2: replay after rename changes no row counts');

-- エラー（何も書かない） ----------------------------------------------------------
set local role service_role;
-- 順番を入れ替えた再実行は別の家族の作成とみなされ、2 人とも家族にいる
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a2', 'ママ', 'preset2',
  'ac010100-0000-4000-8000-0000000000a1', 'パパ', 'preset1')), 'SC013 already_in_family', 'AC2: swapped order is already_in_family');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a1', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a4', 'ママ', 'preset2')), 'SC013 already_in_family', 'AC2: adult 1 already in a family is refused');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a3', 'ママ', 'preset2')), 'SC013 already_in_family', 'AC2: adult 2 in another existing family is refused');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac0101ff-0000-4000-8000-0000000000ff', 'ママ', 'preset2')), 'SC014 unknown_user', 'AC2: an id not in auth.users is unknown_user');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac0101ff-0000-4000-8000-0000000000ff', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a4', 'ママ', 'preset2')), 'SC014 unknown_user', 'AC2: unknown adult 1 is unknown_user');
select is(qa_e010_sf.err(qa_e010_sf.call(E'QA E-010 sf あいうえおかきくけ', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'preset2')), 'SC011 invalid_value family_name', 'AC2: family name of 21 chars is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call(E' 　\t\n', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'preset2')), 'SC011 invalid_value family_name', 'AC2: blank family name is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'おとなＡ１２３４５６７', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'preset2')), 'SC011 invalid_value display_name', 'AC2: display name of 11 chars is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', '　', 'preset2')), 'SC011 invalid_value display_name', 'AC2: blank display name is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset9',
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'preset2')), 'SC011 invalid_value icon', 'AC2: icon preset9 is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'drop')), 'SC011 invalid_value icon', 'AC2: a non-preset icon is invalid');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a5', ' パパ ', 'preset2')), 'SC012 duplicate_display_name', 'AC2: the two adults with the same name is duplicate');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-0000000000a4', 'ママ', 'preset2')), '22023 invalid_argument', 'AC2: the same user twice is invalid_argument');
select is(qa_e010_sf.err(qa_e010_sf.call('QA E-010 sf x', 'ac010100-0000-4000-8000-0000000000a4', 'パパ', null,
  'ac010100-0000-4000-8000-0000000000a5', 'ママ', 'preset2')), '22023 invalid_argument', 'AC2: a null argument is invalid_argument');
reset role;
select is(qa_e010_sf.snap(), current_setting('t.snap1'), 'AC2: every refused call wrote nothing');
select is((select count(*)::int from public.members where user_id in ('ac010100-0000-4000-8000-0000000000a4', 'ac010100-0000-4000-8000-0000000000a5')),
  0, 'AC2: the unassigned users are still in no family');

-- 境界値（家族名 20 文字・表示名 10 文字）で作れる -----------------------------------
set local role service_role;
select set_config('t.rb', (public.setup_fixed_family(E'\tQA E-010 sf あいうえおかきく　', 'ac010100-0000-4000-8000-0000000000a4', 'おとなＡ１２３４５６',
  'preset8', 'ac010100-0000-4000-8000-0000000000a5', 'おとなＢ１２３４５６', 'preset7'))::text, true);
reset role;
select is(current_setting('t.rb')::jsonb ->> 'outcome', 'created', 'AC2: 20-char family name and 10-char display names are accepted');
select is((select char_length(name) from public.families where id = (current_setting('t.rb')::jsonb ->> 'family_id')::uuid), 20,
  'AC2: the 20-char family name is stored without surrounding blanks');

-- 作った家族で大人 2 人が同じ家族として押印できる（E-002 の stamp） ---------------------
insert into public.routines (id, family_id, title, icon, sort_order) values
  ('ac010300-0000-4000-8000-000000000001', current_setting('t.fam')::uuid, 'QA r', 'drop', 1);
insert into public.routine_assignees (family_id, routine_id, member_id)
select current_setting('t.fam')::uuid, 'ac010300-0000-4000-8000-000000000001', m.id
from public.members m where m.family_id = current_setting('t.fam')::uuid;
-- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやること（大人 2 人が担当）を足す
insert into public.routines (id, family_id, title, icon, sort_order) values
  ('ac010300-0000-4000-8000-000000000002', current_setting('t.fam')::uuid, 'QA r unstamped', 'drop', 2);
insert into public.routine_assignees (family_id, routine_id, member_id)
select current_setting('t.fam')::uuid, 'ac010300-0000-4000-8000-000000000002', m.id
from public.members m where m.family_id = current_setting('t.fam')::uuid;

select set_config('request.jwt.claims', json_build_object('sub', 'ac010100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select is((public.stamp('ac010300-0000-4000-8000-000000000001', (current_setting('t.r')::jsonb -> 'member_ids' ->> 0)::uuid,
  public.family_today(current_setting('t.fam')::uuid, now()), gen_random_uuid())) ->> 'outcome', 'created', 'AC2: adult 1 stamps for themself');
select is((public.stamp('ac010300-0000-4000-8000-000000000001', (current_setting('t.r')::jsonb -> 'member_ids' ->> 1)::uuid,
  public.family_today(current_setting('t.fam')::uuid, now()), gen_random_uuid())) ->> 'energy_balance', '2', 'AC2: adult 1 stamps for adult 2 (balance 2)');
select set_config('request.jwt.claims', json_build_object('sub', 'ac010100-0000-4000-8000-0000000000a2', 'role', 'authenticated')::text, true);
select is((select count(*)::int from public.stamps where family_id = current_setting('t.fam')::uuid), 2, 'AC2: adult 2 sees both stamps of the family');
select is((select count(*)::int from public.members where family_id = current_setting('t.fam')::uuid), 2, 'AC2: adult 2 sees both adults');
reset role;
select is((select coalesce(sum(amount), 0)::int from public.energy_ledger where family_id = current_setting('t.fam')::uuid),
  (select energy_balance from public.family_state where family_id = current_setting('t.fam')::uuid), 'AC2: ledger sum equals balance after stamping');

select * from finish();
rollback;
