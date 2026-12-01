-- E-002-be: public の全テーブル・全関数の横断検査（権限の契約は D-200）
-- テーブル名・関数名を書き並べず列挙するので、後から足したものも対象になる。
-- 失敗メッセージの have に、引っかかったテーブル・権限・関数が出る
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

-- 許可リスト ------------------------------------------------------------------
-- クライアントロール（anon・authenticated）の直接書き込みを許すテーブル名
select set_config('t.writable_tables', array[]::text[]::text, true);
-- anon の EXECUTE を許す関数（regprocedure の文字列表現。引数の型まで書く）
select set_config('t.anon_functions', array[]::text[]::text, true);

create temp view guard_tables as
  select c.oid, c.relname::text as name, c.relrowsecurity
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p');

-- テーブル --------------------------------------------------------------------
select cmp_ok(
  (select count(*) from guard_tables), '>=', 7::bigint,
  'guard: at least 7 public tables are enumerated'
);

select is(
  array(select name from guard_tables where not relrowsecurity order by 1),
  array[]::text[],
  'guard: every public table has row level security enabled'
);

-- 列単位の GRANT も書き込みになるので INSERT・UPDATE は列の権限も見る
select is(
  array(
    select format('%s: %s %s', t.name, r.role_name, p.privilege)
    from guard_tables t
    cross join (values ('anon'), ('authenticated')) as r (role_name)
    cross join (values ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE')) as p (privilege)
    where t.name <> all (current_setting('t.writable_tables')::text[])
      and (
        has_table_privilege(r.role_name, t.oid, p.privilege)
        or case when p.privilege in ('INSERT', 'UPDATE')
             then has_any_column_privilege(r.role_name, t.oid, p.privilege)
             else false
           end
      )
    order by 1
  ),
  array[]::text[],
  'guard: anon and authenticated cannot write to any public table'
);

-- 関数 ------------------------------------------------------------------------
create temp view guard_functions as
  select p.oid, p.oid::regprocedure::text as signature
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prokind = 'f'
    and not exists (
      select 1 from pg_catalog.pg_depend d
      where d.classid = 'pg_catalog.pg_proc'::regclass
        and d.objid = p.oid
        and d.deptype = 'e'
    );

select cmp_ok(
  (select count(*) from guard_functions), '>=', 3::bigint,
  'guard: the public RPCs are enumerated'
);

select is(
  array(
    select signature from guard_functions
    where signature <> all (current_setting('t.anon_functions')::text[])
      and has_function_privilege('anon', oid, 'EXECUTE')
    order by 1
  ),
  array[]::text[],
  'guard: anon cannot execute any public function'
);

select * from finish();
rollback;
