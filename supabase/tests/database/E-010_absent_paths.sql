-- E-010-be: 作らない経路の確認（受入条件 7。D-203 / D-122）
-- invites テーブルも、招待・参加・家族作成の関数も無い
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

select hasnt_table('public', 'invites', 'no public.invites table');

-- private.create_family_state は E-002 の trigger 関数（families 追加時に family_state を作る）。
-- 家族を作る経路ではないので、この 1 つだけ除く
select is(
  (select coalesce(array_agg(n.nspname || '.' || p.proname order by n.nspname, p.proname), '{}')
   from pg_proc p
   join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private')
     and p.proname ~* '(invite|join|create_family)'
     and not (n.nspname = 'private' and p.proname = 'create_family_state')),
  '{}'::text[],
  'no function with invite / join / create_family in its name in public or private'
);

select hasnt_function('public', 'accept_invite', 'no public.accept_invite');

select * from finish();
rollback;
