-- E-002-ios: seed の全ルーティンのアイコンは線画（塗り .fill と figure.* を入れない）（D-087・D-305）
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

select cmp_ok((select count(*) from public.routines), '>', 0::bigint, 'seed: routines が入っている');

select is_empty(
  $$ select title, icon from public.routines where icon like '%.fill%' $$,
  'seed: routines の icon に .fill（塗り）を含まない'
);

select is_empty(
  $$ select title, icon from public.routines where icon like 'figure.%' $$,
  'seed: routines の icon が figure. で始まらない（塗りで描かれる）'
);

select * from finish();
rollback;
