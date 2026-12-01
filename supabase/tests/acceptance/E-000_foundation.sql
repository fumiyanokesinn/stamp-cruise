-- E-000 受入（QA）: ローカル Supabase の土台。後続エピックの migrations で崩れない不変条件だけを見る
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

-- pgTAP が extensions スキーマに入り、acceptance/ が make verify-db から実行される（F-0002 / F-0011）
select has_extension('extensions', 'pgtap', 'acceptance: pgtap is installed in extensions schema');
select pass('acceptance: supabase/tests/acceptance is executed by make verify-db');

-- Auth の土台（F-0013 のサインアップ先、後続 RLS が使う auth.uid()）
select has_schema('auth', 'acceptance: auth schema exists');
select has_table('auth', 'users', 'acceptance: auth.users exists');
select has_function('auth', 'uid', 'acceptance: auth.uid() exists for RLS');

-- クライアントが使うロール
select has_role('anon', 'acceptance: role anon exists');
select has_role('authenticated', 'acceptance: role authenticated exists');
select has_role('service_role', 'acceptance: role service_role exists');

-- migrations の履歴テーブル（db reset で migrations が適用される入口）
select has_schema('supabase_migrations', 'acceptance: supabase_migrations schema exists');

select * from finish();
rollback;
