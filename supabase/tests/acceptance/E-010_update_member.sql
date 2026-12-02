-- E-010-be 受入（QA）条件 5: メンバーの変更 update_member（F-0611）
-- 契約 D-203 (b-2) (backend PM)。seed に依存せず、ファイル内で家族・ユーザーを作る（D-201 (1)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

create schema qa_e010_um;
grant usage on schema qa_e010_um to anon, authenticated;

create function qa_e010_um.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'ok';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlstate || ' ' || sqlerrm || coalesce(' ' || nullif(v_detail, ''), '');
end;
$$;

-- このファイルのメンバーの全列（ロールに関係なく読む）
create function qa_e010_um.all_rows() returns text language sql security definer set search_path = '' as $$
  select string_agg(format('%s|%s|%s|%s|%s|%s|%s|%s', m.id, m.family_id, coalesce(m.user_id::text, 'null'), m.display_name,
    m.icon, m.role, coalesce(m.client_id::text, 'null'), m.created_at), ';' order by m.id)
  from public.members m where m.family_id in ('ac010000-0000-4000-8000-00000000b00a', 'ac010000-0000-4000-8000-00000000b00b');
$$;
create function qa_e010_um.name_icon(p_id uuid) returns text language sql security definer set search_path = '' as $$
  select m.display_name || '/' || m.icon from public.members m where m.id = p_id;
$$;
create function qa_e010_um.fixed_cols(p_id uuid) returns text language sql security definer set search_path = '' as $$
  select format('%s|%s|%s|%s|%s', m.family_id, coalesce(m.user_id::text, 'null'), m.role, coalesce(m.client_id::text, 'null'), m.created_at)
  from public.members m where m.id = p_id;
$$;

create function qa_e010_um.upd(p_member text, p_name text, p_icon text) returns text language sql as $$
  select format('select public.update_member(%s, %s, %s)',
    coalesce(quote_literal(p_member) || '::uuid', 'null'), coalesce(quote_literal(p_name), 'null'), coalesce(quote_literal(p_icon), 'null'));
$$;

grant execute on all functions in schema qa_e010_um to anon, authenticated;

create function pg_temp.as_user(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;

-- 準備: 家族 A（大人 a1・a2、子ども ac）、家族 B（大人 b1）、どの家族にもいない d1
insert into auth.users (id, email) values
  ('ac010100-0000-4000-8000-00000000b0a1', 'qa-e010-um-a1@example.test'),
  ('ac010100-0000-4000-8000-00000000b0a2', 'qa-e010-um-a2@example.test'),
  ('ac010100-0000-4000-8000-00000000b0b1', 'qa-e010-um-b1@example.test'),
  ('ac010100-0000-4000-8000-00000000b0d1', 'qa-e010-um-d1@example.test');
insert into public.families (id, name) values
  ('ac010000-0000-4000-8000-00000000b00a', 'QA E-010 um A'),
  ('ac010000-0000-4000-8000-00000000b00b', 'QA E-010 um B');
insert into public.members (id, family_id, user_id, display_name, icon, role, client_id) values
  ('ac010200-0000-4000-8000-00000000b0a1', 'ac010000-0000-4000-8000-00000000b00a', 'ac010100-0000-4000-8000-00000000b0a1', 'パパ', 'preset1', 'adult', null),
  ('ac010200-0000-4000-8000-00000000b0a2', 'ac010000-0000-4000-8000-00000000b00a', 'ac010100-0000-4000-8000-00000000b0a2', 'ママ', 'preset2', 'adult', null),
  ('ac010200-0000-4000-8000-00000000b0ac', 'ac010000-0000-4000-8000-00000000b00a', null, 'こども', 'preset3', 'child', 'ac010400-0000-4000-8000-00000000b0c1'),
  ('ac010200-0000-4000-8000-00000000b0b1', 'ac010000-0000-4000-8000-00000000b00b', 'ac010100-0000-4000-8000-00000000b0b1', 'よそ', 'preset1', 'adult', null);

select set_config('t.fixed_a1', qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0a1'), true);
select set_config('t.fixed_a2', qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0a2'), true);
select set_config('t.fixed_ac', qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0ac'), true);

-- 家族の大人が自分・他の大人・子どもを変える ------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000b0a1');
set local role authenticated;
select set_config('t.u1', (public.update_member('ac010200-0000-4000-8000-00000000b0a1', ' おとうさん　', 'preset5'))::text, true);
select is(current_setting('t.u1')::jsonb ->> 'outcome', 'updated', 'AC5: adult changes own name and icon (updated)');
select is(current_setting('t.u1')::jsonb -> 'member' ->> 'display_name', 'おとうさん', 'AC5: returned name is trimmed');
select is(current_setting('t.u1')::jsonb -> 'member' ->> 'icon', 'preset5', 'AC5: returned icon is the new one');
select is(qa_e010_um.name_icon('ac010200-0000-4000-8000-00000000b0a1'), 'おとうさん/preset5', 'AC5: own row is changed');
select is((public.update_member('ac010200-0000-4000-8000-00000000b0a2', 'おかあさん', 'preset6')) ->> 'outcome', 'updated',
  'AC5: adult changes the other adult (updated)');
select is(qa_e010_um.name_icon('ac010200-0000-4000-8000-00000000b0a2'), 'おかあさん/preset6', 'AC5: the other adult''s row is changed');
select is((public.update_member('ac010200-0000-4000-8000-00000000b0ac', 'ゆい', 'preset7')) ->> 'outcome', 'updated',
  'AC5: adult changes the child (updated)');
select is(qa_e010_um.name_icon('ac010200-0000-4000-8000-00000000b0ac'), 'ゆい/preset7', 'AC5: the child''s row is changed');
-- もう一人の大人も同じ権限
select pg_temp.as_user('ac010100-0000-4000-8000-00000000b0a2');
select is((public.update_member('ac010200-0000-4000-8000-00000000b0a1', 'パパ', 'preset1')) ->> 'outcome', 'updated',
  'AC5: the other adult can change adult 1 back (same rights)');
-- アイコンだけの変更
select is((public.update_member('ac010200-0000-4000-8000-00000000b0a1', 'パパ', 'preset4')) -> 'member' ->> 'icon', 'preset4',
  'AC5: icon-only change returns the new icon');
select is(qa_e010_um.name_icon('ac010200-0000-4000-8000-00000000b0a1'), 'パパ/preset4', 'AC5: icon-only change is stored');
select is((public.update_member('ac010200-0000-4000-8000-00000000b0a1', 'パパ', 'preset1')) ->> 'outcome', 'updated',
  'AC5: icon changed back (updated)');

-- 同じ値での再送 ------------------------------------------------------------------
select set_config('t.before', qa_e010_um.all_rows(), true);
select set_config('t.r1', (public.update_member('ac010200-0000-4000-8000-00000000b0a1', 'パパ', 'preset1'))::text, true);
select set_config('t.r2', (public.update_member('ac010200-0000-4000-8000-00000000b0a1', '　パパ ', 'preset1'))::text, true);
select is(current_setting('t.r1')::jsonb ->> 'outcome', 'unchanged', 'AC5: resend with the same values is unchanged');
select is(current_setting('t.r2')::jsonb ->> 'outcome', 'unchanged', 'AC5: resend with the same values plus blanks is unchanged');
select is(current_setting('t.r1')::jsonb -> 'member', current_setting('t.r2')::jsonb -> 'member', 'AC5: both resends return the same member');
select is(qa_e010_um.all_rows(), current_setting('t.before'), 'AC5: resends changed nothing');

-- 名前の不正・家族内の重複 ---------------------------------------------------------
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', 'おとうさん１２３４５６', 'preset1')),
  'SC011 invalid_value display_name', 'AC5: 11-char name is invalid');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', E'　\n ', 'preset1')),
  'SC011 invalid_value display_name', 'AC5: blank name is invalid');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', 'パパ', 'preset10')),
  'SC011 invalid_value icon', 'AC5: icon preset10 is invalid');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', ' おかあさん', 'preset1')),
  'SC012 duplicate_display_name', 'AC5: the name of another member of the family is duplicate');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0ac', 'パパ', 'preset3')),
  'SC012 duplicate_display_name', 'AC5: a child cannot take an adult''s name');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', null, 'preset1')),
  '22023 invalid_argument', 'AC5: a null argument is invalid_argument');
-- 別家族の名前とは重複にならない
select is((public.update_member('ac010200-0000-4000-8000-00000000b0ac', 'よそ', 'preset3')) ->> 'outcome', 'updated',
  'AC5: a name used only in another family is accepted');
select is((public.update_member('ac010200-0000-4000-8000-00000000b0ac', 'ゆい', 'preset7')) ->> 'outcome', 'updated',
  'AC5: rename back');
select set_config('t.before', qa_e010_um.all_rows(), true);
reset role;

-- 別家族・どの家族にもいない人・anon は変えられない --------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000b0b1');
set local role authenticated;
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', 'のっとり', 'preset8')),
  '42501 not_family_member', 'AC5: an adult of another family cannot change an adult of family A');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0ac', 'のっとり', 'preset8')),
  '42501 not_family_member', 'AC5: an adult of another family cannot change a child of family A');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-0000000000ff', 'のっとり', 'preset8')),
  '42501 not_family_member', 'AC5: a member id that does not exist gives the same error');
select pg_temp.as_user('ac010100-0000-4000-8000-00000000b0d1');
select is(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', 'のっとり', 'preset8')),
  '42501 not_family_member', 'AC5: a signed-in user in no family cannot change anyone');
reset role;
select set_config('request.jwt.claims', '', true);
set local role anon;
select matches(qa_e010_um.err(qa_e010_um.upd('ac010200-0000-4000-8000-00000000b0a1', 'のっとり', 'preset8')),
  '^42501 permission denied', 'AC5: anon cannot execute update_member (permission denied)');
reset role;
select is(qa_e010_um.all_rows(), current_setting('t.before'), 'AC5: refused and invalid calls changed nothing');

-- role・user_id・家族は変えられない ----------------------------------------------------
select is(qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0a1'), current_setting('t.fixed_a1'), 'AC5: adult 1 family/user_id/role/client_id/created_at unchanged');
select is(qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0a2'), current_setting('t.fixed_a2'), 'AC5: adult 2 family/user_id/role/client_id/created_at unchanged');
select is(qa_e010_um.fixed_cols('ac010200-0000-4000-8000-00000000b0ac'), current_setting('t.fixed_ac'), 'AC5: child family/user_id/role/client_id/created_at unchanged');
select is((select array_agg(a order by a) from pg_proc p join pg_namespace n on n.oid = p.pronamespace, unnest(p.proargnames) a
           where n.nspname = 'public' and p.proname = 'update_member'), array['p_display_name', 'p_icon', 'p_member_id'],
  'AC5: update_member has no argument for role, user_id or family');
select ok(not has_function_privilege('anon', 'public.update_member(uuid, text, text)', 'execute'), 'AC5: anon cannot execute update_member');
select ok((select p.prosecdef and p.proconfig::text like '%search_path=%' from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname = 'update_member'), 'AC5: update_member is security definer with search_path');

select * from finish();
rollback;
