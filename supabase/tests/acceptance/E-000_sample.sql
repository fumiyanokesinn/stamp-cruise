-- E-000: QA が受入テストに置き換えてよいサンプル
begin;
create extension if not exists pgtap with schema extensions;
select plan(2);

select has_table('auth', 'users', 'acceptance: auth.users table exists');
select ok(true, 'acceptance dir is executed');

select * from finish();
rollback;
