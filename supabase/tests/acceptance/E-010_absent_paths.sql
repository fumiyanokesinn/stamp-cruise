-- E-010-be 受入（QA）条件 1: 不要な経路が無い（F-0621）
-- invites テーブル、家族作成・招待コードの発行・参加（accept_invite を含む）の RPC が無い（D-067 (PMO)・D-122）。
-- migrations が追記だけであることは `git diff --name-status origin/main...HEAD -- supabase/migrations/` で別に確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

select hasnt_table('public', 'invites', 'AC1: no public.invites table');
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where c.relname ilike '%invite%' and n.nspname not in ('pg_catalog', 'information_schema', 'auth')), 0,
  'AC1: no invite table in any app schema');
select hasnt_function('public', 'accept_invite', 'AC1: no public.accept_invite');
select hasnt_function('public', 'create_invite', 'AC1: no public.create_invite');
select hasnt_function('public', 'create_family', 'AC1: no public.create_family');
select hasnt_function('public', 'join_family', 'AC1: no public.join_family');
-- 名前に invite・join・accept を含む関数が API に公開されるスキーマに無い
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'graphql_public') and (p.proname ilike '%invite%' or p.proname ilike '%join%' or p.proname ilike '%accept%')), 0,
  'AC1: no invite / join / accept function in the API schemas');
-- 家族の無い人（authenticated）が呼べる関数で家族を作れない: setup_fixed_family は authenticated に無い
select ok(not has_function_privilege('authenticated', 'public.setup_fixed_family(text, uuid, text, text, uuid, text, text)', 'execute'),
  'AC1: a user without a family cannot create one through setup_fixed_family');
-- 招待コードの列も無い
select is((select count(*)::int from information_schema.columns where table_schema = 'public' and column_name ilike '%invite%'), 0,
  'AC1: no invite column in public tables');

select * from finish();
rollback;
