-- E-010-be 受入（QA）条件 7・8: 読み取りの範囲と直接書き込みの拒否（F-0625・F-0626）
-- 契約 D-203 (d)(e) (backend PM)・D-200 の権限。seed に依存せず、ファイル内で家族・ユーザーを作る（D-201 (1)）。
-- 表全体の件数は共有スタックの他の行で揺れるので、「見える行がすべて自分の家族の行か」で確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(51);

create schema qa_e010_rls;
grant usage on schema qa_e010_rls to anon, authenticated;

create function qa_e010_rls.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate || ' ' || sqlerrm;
end;
$$;

-- 呼んだロールの RLS で、指定の家族以外の行が何行見えるか・指定の家族の行が何行見えるか
create function qa_e010_rls.visible(p_table text, p_family uuid) returns text language plpgsql as $$
declare v_own int; v_other int; v_col text := case when p_table = 'families' then 'id' else 'family_id' end;
begin
  execute format('select count(*) from public.%I where %I = $1', p_table, v_col) into v_own using p_family;
  execute format('select count(*) from public.%I where %I is distinct from $1', p_table, v_col) into v_other using p_family;
  return format('own=%s other=%s', v_own, v_other);
end;
$$;
create function qa_e010_rls.total(p_table text) returns int language plpgsql as $$
declare v int;
begin
  execute format('select count(*) from public.%I', p_table) into v;
  return v;
end;
$$;
grant execute on all functions in schema qa_e010_rls to anon, authenticated;

-- 準備: 固定の家族は setup_fixed_family で作る（A: 大人 a1・a2）。子どもは add_child。家族 B は大人 b1。どの家族にもいない d1
insert into auth.users (id, email) values
  ('ac010100-0000-4000-8000-00000000c0a1', 'qa-e010-rls-a1@example.test'),
  ('ac010100-0000-4000-8000-00000000c0a2', 'qa-e010-rls-a2@example.test'),
  ('ac010100-0000-4000-8000-00000000c0b1', 'qa-e010-rls-b1@example.test'),
  ('ac010100-0000-4000-8000-00000000c0d1', 'qa-e010-rls-d1@example.test');
set local role service_role;
select set_config('t.a', (public.setup_fixed_family('QA E-010 rls A', 'ac010100-0000-4000-8000-00000000c0a1', 'パパ', 'preset1',
  'ac010100-0000-4000-8000-00000000c0a2', 'ママ', 'preset2'))::text, true);
select set_config('t.b', (public.setup_fixed_family('QA E-010 rls B', 'ac010100-0000-4000-8000-00000000c0b1', 'よそ1', 'preset1',
  'ac010100-0000-4000-8000-00000000c0d1', 'よそ2', 'preset2'))::text, true);
reset role;
-- d1 は B から外して「どの家族にもいないログインユーザー」にする
delete from public.members where user_id = 'ac010100-0000-4000-8000-00000000c0d1';
select set_config('t.fa', current_setting('t.a')::jsonb ->> 'family_id', true);
select set_config('t.fb', current_setting('t.b')::jsonb ->> 'family_id', true);
select set_config('request.jwt.claims', json_build_object('sub', 'ac010100-0000-4000-8000-00000000c0a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select public.add_child(current_setting('t.fa')::uuid, 'こども', 'preset3', gen_random_uuid());
reset role;

create function pg_temp.as_user(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;

-- 条件 7: 家族のメンバーは自分の家族だけ読める ------------------------------------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000c0a2');
set local role authenticated;
select is(qa_e010_rls.visible('families', current_setting('t.fa')::uuid), 'own=1 other=0', 'AC7: adult of A sees only family A in families');
select is(qa_e010_rls.visible('members', current_setting('t.fa')::uuid), 'own=3 other=0', 'AC7: adult of A sees the 3 members of A and nothing else');
select is(qa_e010_rls.visible('family_state', current_setting('t.fa')::uuid), 'own=1 other=0', 'AC7: adult of A sees only A in family_state');
select is((select count(*)::int from public.families where id = current_setting('t.fb')::uuid), 0, 'AC7: family B row is 0 rows for A');
select is((select count(*)::int from public.members where family_id = current_setting('t.fb')::uuid), 0, 'AC7: members of B are 0 rows for A');
-- 契約 (e): user_id = auth.uid() で自分の家族 id・メンバー id を取る
select is((select count(*)::int from public.members where user_id = auth.uid()), 1, 'AC7: own member row by user_id = auth.uid() is exactly 1 row');
select is((select family_id::text from public.members where user_id = auth.uid()), current_setting('t.fa'), 'AC7: the path gives own family id');
select is((select id::text from public.members where user_id = auth.uid()), current_setting('t.a')::jsonb -> 'member_ids' ->> 1,
  'AC7: the path gives own member id (adult 2)');
-- 別家族の大人の行を user_id で引いても見えない
select is((select count(*)::int from public.members where user_id = 'ac010100-0000-4000-8000-00000000c0b1'), 0,
  'AC7: looking up the other family''s adult by user_id gives 0 rows');
select pg_temp.as_user('ac010100-0000-4000-8000-00000000c0a1');
select is((select id::text from public.members where user_id = auth.uid()), current_setting('t.a')::jsonb -> 'member_ids' ->> 0,
  'AC7: adult 1 gets own member id by the same path');

select pg_temp.as_user('ac010100-0000-4000-8000-00000000c0b1');
select is(qa_e010_rls.visible('families', current_setting('t.fb')::uuid), 'own=1 other=0', 'AC7: adult of B sees only family B');
select is(qa_e010_rls.visible('members', current_setting('t.fb')::uuid), 'own=1 other=0', 'AC7: adult of B sees only members of B');
select is((select count(*)::int from public.members where family_id = current_setting('t.fa')::uuid), 0, 'AC7: members of A (incl. the child) are 0 rows for B');

-- どの家族にもいないログインユーザーは何も読めない
select pg_temp.as_user('ac010100-0000-4000-8000-00000000c0d1');
select is(qa_e010_rls.total('families'), 0, 'AC7: user in no family sees 0 families');
select is(qa_e010_rls.total('members'), 0, 'AC7: user in no family sees 0 members');
select is(qa_e010_rls.total('family_state'), 0, 'AC7: user in no family sees 0 family_state');
select is((select count(*)::int from public.members where user_id = auth.uid()), 0, 'AC7: user in no family gets 0 rows by the contract path');
reset role;

-- anon は 0 行
select set_config('request.jwt.claims', '', true);
set local role anon;
select is(qa_e010_rls.total('families'), 0, 'AC7: anon sees 0 families');
select is(qa_e010_rls.total('members'), 0, 'AC7: anon sees 0 members');
select is(qa_e010_rls.total('family_state'), 0, 'AC7: anon sees 0 family_state');
reset role;

-- 条件 8: authenticated から families・members・family_state への直接書き込み ---------------
select pg_temp.as_user('ac010100-0000-4000-8000-00000000c0a1');
set local role authenticated;
select matches(qa_e010_rls.err(format('insert into public.families (name) values (%L)', 'QA E-010 rls direct')), '^42501 ',
  'AC8: INSERT into families is refused');
select matches(qa_e010_rls.err(format('update public.families set name = %L where id = %L', 'x', current_setting('t.fa'))), '^42501 ',
  'AC8: UPDATE of own families row is refused');
select matches(qa_e010_rls.err(format('update public.families set day_start_hour = 0 where id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: UPDATE of day_start_hour is refused');
select matches(qa_e010_rls.err(format('delete from public.families where id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: DELETE of own family is refused');
select matches(qa_e010_rls.err(format('insert into public.members (family_id, user_id, display_name, icon, role) values (%L, %L, %L, %L, %L)',
  current_setting('t.fa'), 'ac010100-0000-4000-8000-00000000c0d1', 'しんにゅう', 'preset4', 'adult')), '^42501 ',
  'AC8: INSERT into members (adding an adult) is refused');
select matches(qa_e010_rls.err(format('insert into public.members (family_id, display_name, icon, role) values (%L, %L, %L, %L)',
  current_setting('t.fa'), 'こども2', 'preset4', 'child')), '^42501 ', 'AC8: INSERT into members (adding a child directly) is refused');
select matches(qa_e010_rls.err(format('update public.members set display_name = %L where family_id = %L', 'x', current_setting('t.fa'))), '^42501 ',
  'AC8: UPDATE of members display_name is refused');
select matches(qa_e010_rls.err(format('update public.members set role = %L where user_id = %L', 'adult', auth.uid())), '^42501 ',
  'AC8: UPDATE of members role is refused');
select matches(qa_e010_rls.err(format('update public.members set family_id = %L where user_id = %L', current_setting('t.fb'), auth.uid())), '^42501 ',
  'AC8: UPDATE of members family_id (moving to another family) is refused');
select matches(qa_e010_rls.err(format('update public.members set client_id = gen_random_uuid() where family_id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: UPDATE of the new members.client_id column is refused');
select matches(qa_e010_rls.err(format('delete from public.members where family_id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: DELETE from members is refused');
select matches(qa_e010_rls.err(format('insert into public.family_state (family_id, energy_balance) values (%L, 0)', current_setting('t.fb'))), '^42501 ',
  'AC8: INSERT into family_state is refused');
select matches(qa_e010_rls.err(format('update public.family_state set energy_balance = 100 where family_id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: UPDATE of family_state balance is refused');
select matches(qa_e010_rls.err(format('delete from public.family_state where family_id = %L', current_setting('t.fa'))), '^42501 ',
  'AC8: DELETE from family_state is refused');
reset role;

-- E-002 の 7 テーブルすべてで INSERT・UPDATE・DELETE・TRUNCATE の権限が authenticated・anon に無い（維持）
select is((select count(*)::int from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) t,
             unnest(array['authenticated', 'anon']) r, unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
           where has_table_privilege(r, 'public.' || t, p)), 0,
  'AC8: authenticated and anon have no INSERT/UPDATE/DELETE/TRUNCATE on the 7 tables');
select is((select count(*)::int from unnest(array['families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state']) t,
             unnest(array['authenticated', 'anon']) r, unnest(array['INSERT', 'UPDATE']) p
           where has_any_column_privilege(r, 'public.' || t, p)), 0,
  'AC8: no column-level INSERT/UPDATE grant either (including members.client_id)');
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relname in ('families', 'members', 'routines', 'routine_assignees', 'stamps', 'energy_ledger', 'family_state')
             and c.relrowsecurity), 7, 'AC8: RLS stays enabled on the 7 tables');
-- 書き込みを許す policy が無い
select is((select count(*)::int from pg_policies where schemaname = 'public'
           and tablename in ('families', 'members', 'family_state') and cmd <> 'SELECT'), 0,
  'AC8: no non-SELECT policy on families, members, family_state');

-- 直接書き込みの試みの後も A・B の行は変わらない
select is((select name || '/' || day_start_hour from public.families where id = current_setting('t.fa')::uuid), 'QA E-010 rls A/4', 'AC8: family A unchanged');
select is((select count(*)::int from public.members where family_id = current_setting('t.fa')::uuid), 3, 'AC8: members of A unchanged (3)');
select is((select energy_balance from public.family_state where family_id = current_setting('t.fa')::uuid), 0, 'AC8: balance of A unchanged (0)');
select is((select count(*)::int from public.members where user_id = 'ac010100-0000-4000-8000-00000000c0d1'), 0, 'AC8: the outsider was not added');

-- anon も直接書けない
set local role anon;
select matches(qa_e010_rls.err(format('insert into public.families (name) values (%L)', 'QA E-010 rls anon')), '^42501 ', 'AC8: anon INSERT into families is refused');
select matches(qa_e010_rls.err(format('update public.members set display_name = %L', 'x')), '^42501 ', 'AC8: anon UPDATE of members is refused');
select matches(qa_e010_rls.err(format('delete from public.family_state where family_id = %L', current_setting('t.fa'))), '^42501 ', 'AC8: anon DELETE from family_state is refused');
reset role;

-- RPC の実行権限 ---------------------------------------------------------------
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')), 0,
  'AC8: anon can execute no security definer function in public');
select ok(not has_function_privilege('authenticated', 'public.setup_fixed_family(text, uuid, text, text, uuid, text, text)', 'execute'),
  'AC8: authenticated cannot execute setup_fixed_family');
select ok(not has_function_privilege('anon', 'public.setup_fixed_family(text, uuid, text, text, uuid, text, text)', 'execute'),
  'AC8: anon cannot execute setup_fixed_family');
select ok(has_function_privilege('service_role', 'public.setup_fixed_family(text, uuid, text, text, uuid, text, text)', 'execute'),
  'AC8: service_role can execute setup_fixed_family');
select ok(not has_schema_privilege('authenticated', 'private', 'usage') and not has_schema_privilege('anon', 'private', 'usage'),
  'AC8: the private schema (member_result) is not reachable by authenticated or anon');
-- private の関数は API から呼べない
set local role authenticated;
select matches(qa_e010_rls.err('select private.member_result(''created'', null::public.members)'), '^42501 ', 'AC8: private.member_result cannot be called');
reset role;
select * from finish();
rollback;
