begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

select has_schema('public', 'public schema exists');
select has_schema('auth', 'auth schema exists');
select has_table('auth', 'users', 'auth.users table exists');

select * from finish();
rollback;
