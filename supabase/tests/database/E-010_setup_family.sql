-- E-010-be-1: setup_fixed_family（受入条件 2。契約は D-203 (a)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(47);

-- 準備 -----------------------------------------------------------------------
-- a1・a2: 新しく作る家族の大人 / n1・n2: エラーのケース用（どの家族にもいない）
-- x1・x2: すでに家族 X の大人（x1 が先） / ee…: auth.users に無い id
insert into auth.users (id, email) values
  ('e0101100-0000-4000-8000-0000000000a1', 'e010-setup-a1@example.test'),
  ('e0101100-0000-4000-8000-0000000000a2', 'e010-setup-a2@example.test'),
  ('e0101100-0000-4000-8000-0000000000b1', 'e010-setup-n1@example.test'),
  ('e0101100-0000-4000-8000-0000000000b2', 'e010-setup-n2@example.test'),
  ('e0101100-0000-4000-8000-0000000000c1', 'e010-setup-x1@example.test'),
  ('e0101100-0000-4000-8000-0000000000c2', 'e010-setup-x2@example.test');

insert into public.families (id, name) values
  ('e0101000-0000-4000-8000-00000000000c', 'e010 family X');

insert into public.members (id, family_id, user_id, display_name, icon, role, created_at) values
  ('e0101200-0000-4000-8000-0000000000c1', 'e0101000-0000-4000-8000-00000000000c',
   'e0101100-0000-4000-8000-0000000000c1', 'x one', 'preset1', 'adult', '2026-01-01 00:00:00+00'),
  ('e0101200-0000-4000-8000-0000000000c2', 'e0101000-0000-4000-8000-00000000000c',
   'e0101100-0000-4000-8000-0000000000c2', 'x two', 'preset2', 'adult', '2026-01-01 00:00:01+00');

-- families・members・family_state の行数（RLS に隠されないよう postgres で数える）
create function pg_temp.counts() returns text language sql as $$
  select format('families=%s members=%s state=%s',
    (select count(*) from public.families),
    (select count(*) from public.members),
    (select count(*) from public.family_state));
$$;

-- SQL を実行して「SQLSTATE message detail」を返す
create function pg_temp.error_of(p_sql text) returns text language plpgsql as $$
declare
  v_state text;
  v_message text;
  v_detail text;
begin
  execute p_sql;
  return 'no error';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_message = message_text, v_detail = pg_exception_detail;
  return concat_ws(' ', v_state, v_message, nullif(v_detail, ''));
end;
$$;

-- setup_fixed_family を呼ぶ SQL（null は null のまま渡す）
create function pg_temp.call_sql(
  p_family text, p_u1 text, p_n1 text, p_i1 text, p_u2 text, p_n2 text, p_i2 text
) returns text language sql as $$
  select format('select public.setup_fixed_family(%L, %L, %L, %L, %L, %L, %L)',
    p_family, p_u1, p_n1, p_i1, p_u2, p_n2, p_i2);
$$;

-- service_role で呼び、「エラー | 行数が呼ぶ前と同じか」を返す
create function pg_temp.err_nowrite(p_sql text) returns text language plpgsql as $$
declare
  v_before text := pg_temp.counts();
  v_err text;
begin
  set local role service_role;
  v_err := pg_temp.error_of(p_sql);
  reset role;
  return v_err || case when pg_temp.counts() = v_before then ' | unchanged' else ' | CHANGED' end;
end;
$$;

-- 受入条件: 新しい家族を作る（境界の値: 家族名 20 文字・表示名 10 文字（全角を含む）・前後に全角スペース等）
select set_config('t.before', pg_temp.counts(), true);
set local role service_role;
select set_config('t.first', public.setup_fixed_family(
  E'　\t' || repeat('家', 10) || repeat('a', 10) || E' \n　',
  'e0101100-0000-4000-8000-0000000000a1', E'　' || '太郎' || 'abcdefgh' || E'\t',
  'preset1',
  'e0101100-0000-4000-8000-0000000000a2', E' ' || repeat('あ', 10) || E'　\n',
  'preset8')::text, true);
reset role;

select is(current_setting('t.first')::jsonb ->> 'outcome', 'created', 'AC2: first call creates');
select is(
  (select to_jsonb(f) - 'id' - 'created_at'
   from public.families f where f.id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid),
  jsonb_build_object('name', repeat('家', 10) || repeat('a', 10), 'timezone', 'Asia/Tokyo', 'day_start_hour', 4),
  'AC2: one family row, name trimmed, timezone Asia/Tokyo, day_start_hour 4'
);
select is(
  (select count(*)::int from public.families where id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid),
  1, 'AC2: exactly one families row'
);
select results_eq(
  $$ select energy_balance, coalesce((select sum(l.amount) from public.energy_ledger l
       where l.family_id = s.family_id), 0)::int
     from public.family_state s
     where s.family_id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid $$,
  $$ values (0, 0) $$,
  'AC2: one family_state row, balance 0 and equal to the ledger sum'
);
select results_eq(
  $$ select role, user_id, display_name, icon from public.members
     where family_id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid
     order by created_at, id $$,
  $$ values
    ('adult'::text, 'e0101100-0000-4000-8000-0000000000a1'::uuid, '太郎abcdefgh'::text, 'preset1'::text),
    ('adult'::text, 'e0101100-0000-4000-8000-0000000000a2'::uuid, repeat('あ', 10), 'preset8'::text) $$,
  'AC2: two adult members in the order passed, names trimmed'
);
select is(
  (select jsonb_agg(m.id order by m.created_at, m.id) from public.members m
   where m.family_id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid),
  current_setting('t.first')::jsonb -> 'member_ids',
  'AC2: member_ids match the member rows (adult 1 first)'
);
select is(
  (select m2.created_at - m1.created_at
   from public.members m1, public.members m2
   where m1.user_id = 'e0101100-0000-4000-8000-0000000000a1'
     and m2.user_id = 'e0101100-0000-4000-8000-0000000000a2'),
  interval '1 millisecond',
  'AC2: adult 2 created_at is adult 1 plus 1 ms'
);
select is(
  pg_temp.counts(),
  (select format('families=%s members=%s state=%s',
     split_part(split_part(current_setting('t.before'), ' ', 1), '=', 2)::int + 1,
     split_part(split_part(current_setting('t.before'), ' ', 2), '=', 2)::int + 2,
     split_part(split_part(current_setting('t.before'), ' ', 3), '=', 2)::int + 1)),
  'AC2: one family, two members and one family_state were added'
);

-- 受入条件: 同じ引数の 2 回目は replayed ----------------------------------------
select set_config('t.before2', pg_temp.counts(), true);
set local role service_role;
select set_config('t.second', public.setup_fixed_family(
  E'　\t' || repeat('家', 10) || repeat('a', 10) || E' \n　',
  'e0101100-0000-4000-8000-0000000000a1', E'　' || '太郎' || 'abcdefgh' || E'\t',
  'preset1',
  'e0101100-0000-4000-8000-0000000000a2', E' ' || repeat('あ', 10) || E'　\n',
  'preset8')::text, true);
reset role;

select is(current_setting('t.second')::jsonb ->> 'outcome', 'replayed', 'AC2: second call is replayed');
select is(
  current_setting('t.second')::jsonb - 'outcome',
  current_setting('t.first')::jsonb - 'outcome',
  'AC2: replay returns the same family_id and member_ids'
);
select is(pg_temp.counts(), current_setting('t.before2'), 'AC2: replay writes no rows');

-- D-203 (a) (6): 表示名などを直接変えた後でも replayed・同じ id ---------------------
update public.members set display_name = 'changed', icon = 'preset5'
where user_id = 'e0101100-0000-4000-8000-0000000000a1';
update public.families set name = 'renamed'
where id = (current_setting('t.first')::jsonb ->> 'family_id')::uuid;

set local role service_role;
select set_config('t.third', public.setup_fixed_family(
  E'　\t' || repeat('家', 10) || repeat('a', 10) || E' \n　',
  'e0101100-0000-4000-8000-0000000000a1', E'　' || '太郎' || 'abcdefgh' || E'\t',
  'preset1',
  'e0101100-0000-4000-8000-0000000000a2', E' ' || repeat('あ', 10) || E'　\n',
  'preset8')::text, true);
reset role;

select is(current_setting('t.third')::jsonb ->> 'outcome', 'replayed', 'AC2: replayed after the display name was changed');
select is(
  current_setting('t.third')::jsonb - 'outcome',
  current_setting('t.first')::jsonb - 'outcome',
  'AC2: same ids after the display name was changed'
);
select is(pg_temp.counts(), current_setting('t.before2'), 'AC2: still no rows added');

-- 既存の家族 X の 2 人を固定順（x1 → x2）で渡すと replayed
select is(
  pg_temp.err_nowrite(pg_temp.call_sql('whatever', 'e0101100-0000-4000-8000-0000000000c1', 'p', 'preset1',
    'e0101100-0000-4000-8000-0000000000c2', 'q', 'preset2')),
  'no error | unchanged', 'AC2: existing family in fixed order is replayed without writing'
);
select is(
  (select public.setup_fixed_family('whatever', 'e0101100-0000-4000-8000-0000000000c1', 'p', 'preset1',
     'e0101100-0000-4000-8000-0000000000c2', 'q', 'preset2')
   from (select set_config('role', 'service_role', true)) s) ->> 'family_id',
  'e0101000-0000-4000-8000-00000000000c', 'AC2: replay of family X returns its family_id'
);
reset role;

-- シグネチャ -----------------------------------------------------------------
select is(
  (select p.proargnames from pg_proc p where p.oid = 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)'::regprocedure),
  array['p_family_name', 'p_adult1_user_id', 'p_adult1_display_name', 'p_adult1_icon',
        'p_adult2_user_id', 'p_adult2_display_name', 'p_adult2_icon'],
  'AC2: no timezone / day_start_hour argument'
);

-- エラーと「何も書かない」 -----------------------------------------------------
select is(pg_temp.err_nowrite(pg_temp.call_sql(null, 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  '22023 invalid_argument | unchanged', 'AC2: null family name');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', null, 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  '22023 invalid_argument | unchanged', 'AC2: null adult 1 user id');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', null)),
  '22023 invalid_argument | unchanged', 'AC2: null adult 2 icon');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b1', 'q', 'preset2')),
  '22023 invalid_argument | unchanged', 'AC2: same user id twice');
select is(pg_temp.err_nowrite(pg_temp.call_sql(E' 　\t\n', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  'SC011 invalid_value family_name | unchanged', 'AC2: blank family name');
select is(pg_temp.err_nowrite(pg_temp.call_sql(repeat('a', 21), 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  'SC011 invalid_value family_name | unchanged', 'AC2: 21-character family name');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', E'　 ', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  'SC011 invalid_value display_name | unchanged', 'AC2: blank display name');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', repeat('あ', 11), 'preset2')),
  'SC011 invalid_value display_name | unchanged', 'AC2: 11-character display name');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset9',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  'SC011 invalid_value icon | unchanged', 'AC2: icon preset9');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset0')),
  'SC011 invalid_value icon | unchanged', 'AC2: icon preset0');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'same', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', E' same　', 'preset2')),
  'SC012 duplicate_display_name | unchanged', 'AC2: same display name after trimming');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000ee', 'q', 'preset2')),
  'SC014 unknown_user | unchanged', 'AC2: user not in auth.users');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000c1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  'SC013 already_in_family | unchanged', 'AC2: adult 1 is already in another family');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000c2', 'q', 'preset2')),
  'SC013 already_in_family | unchanged', 'AC2: adult 2 is already in another family');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000c2', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000c1', 'q', 'preset2')),
  'SC013 already_in_family | unchanged', 'AC2: same family but adult 2 comes first');

-- 判定順
select is(pg_temp.err_nowrite(pg_temp.call_sql(E' ', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', null, 'preset2')),
  '22023 invalid_argument | unchanged', 'order: invalid_argument before invalid_value');
select is(pg_temp.err_nowrite(pg_temp.call_sql(E' ', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000ee', 'q', 'preset2')),
  'SC011 invalid_value family_name | unchanged', 'order: invalid_value before unknown_user');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000ee', 'q', 'preset9')),
  'SC011 invalid_value icon | unchanged', 'order: invalid_value (icon) before unknown_user');
select is(pg_temp.err_nowrite(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000c1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000ee', 'q', 'preset2')),
  'SC014 unknown_user | unchanged', 'order: unknown_user before already_in_family');

-- 権限 -----------------------------------------------------------------------
select is(
  pg_temp.error_of(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
    'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')),
  '42501 not_service_role', 'AC2: a caller that is not service_role is refused inside the function'
);
select is(
  pg_temp.error_of(pg_temp.call_sql(null, null, null, null, null, null, null)),
  '42501 not_service_role', 'order: not_service_role before invalid_argument'
);

set local role authenticated;
select set_config('request.jwt.claims',
  json_build_object('sub', 'e0101100-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
select set_config('t.auth_err', pg_temp.error_of(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')), true);
reset role;
select is(left(current_setting('t.auth_err'), 5), '42501', 'AC2: authenticated gets 42501');

set local role anon;
select set_config('t.anon_err', pg_temp.error_of(pg_temp.call_sql('f', 'e0101100-0000-4000-8000-0000000000b1', 'p', 'preset1',
  'e0101100-0000-4000-8000-0000000000b2', 'q', 'preset2')), true);
reset role;
select is(left(current_setting('t.anon_err'), 5), '42501', 'AC2: anon gets 42501');
select ok(current_setting('t.anon_err') like '%permission denied%', 'AC2: anon is refused by EXECUTE permission');

select is(
  has_function_privilege('anon', 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)', 'EXECUTE'),
  false, 'AC2: anon has no EXECUTE');
select is(
  has_function_privilege('authenticated', 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)', 'EXECUTE'),
  false, 'AC2: authenticated has no EXECUTE');
select is(
  exists (select 1 from pg_proc p, aclexplode(p.proacl) a
          where p.oid = 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)'::regprocedure
            and a.grantee = 0 and a.privilege_type = 'EXECUTE'),
  false, 'AC2: public has no EXECUTE');
select is(
  has_function_privilege('service_role', 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)', 'EXECUTE'),
  true, 'AC2: service_role has EXECUTE');

-- security definer・search_path ---------------------------------------------------
select is(
  (select p.prosecdef from pg_proc p where p.oid = 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)'::regprocedure),
  true, 'AC2: security definer');
select ok(
  (select coalesce(p.proconfig, '{}') && array['search_path=""'] from pg_proc p
   where p.oid = 'public.setup_fixed_family(text,uuid,text,text,uuid,text,text)'::regprocedure),
  'AC2: search_path is set on the function');

select * from finish();
rollback;
