-- E-010-be-2: update_member（D-203 (b-2)・(d)）
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);

-- 準備 -----------------------------------------------------------------------
-- 家族 A: 大人 1（…a1）・大人 2（…a2）・子ども（…a3、client_id あり）。家族 B: 大人（…b1、表示名は A の子どもと同じ）
insert into auth.users (id, email) values
  ('e0103100-0000-4000-8000-0000000000a1', 'e010-update-a1@example.test'),
  ('e0103100-0000-4000-8000-0000000000a2', 'e010-update-a2@example.test'),
  ('e0103100-0000-4000-8000-0000000000b1', 'e010-update-b1@example.test'),
  ('e0103100-0000-4000-8000-0000000000ff', 'e010-update-nobody@example.test');

insert into public.families (id, name) values
  ('e0103000-0000-4000-8000-00000000000a', 'update A'),
  ('e0103000-0000-4000-8000-00000000000b', 'update B');

insert into public.members (id, family_id, user_id, display_name, icon, role, client_id) values
  ('e0103200-0000-4000-8000-0000000000a1', 'e0103000-0000-4000-8000-00000000000a',
   'e0103100-0000-4000-8000-0000000000a1', 'adult 1', 'preset1', 'adult', null),
  ('e0103200-0000-4000-8000-0000000000a2', 'e0103000-0000-4000-8000-00000000000a',
   'e0103100-0000-4000-8000-0000000000a2', 'adult 2', 'preset2', 'adult', null),
  ('e0103200-0000-4000-8000-0000000000a3', 'e0103000-0000-4000-8000-00000000000a',
   null, 'kid', 'preset3', 'child', 'e0103400-0000-4000-8000-0000000000a3'),
  ('e0103200-0000-4000-8000-0000000000b1', 'e0103000-0000-4000-8000-00000000000b',
   'e0103100-0000-4000-8000-0000000000b1', 'shared', 'preset4', 'adult', null);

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

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

create function pg_temp.members_digest() returns text language sql as $$
  select md5(string_agg(m::text, '|' order by m.id)) from public.members m;
$$;

-- 戻り値の member と行が一致するか
create function pg_temp.matches_row(p_result jsonb) returns boolean language sql as $$
  select p_result -> 'member' = (
    select jsonb_build_object('id', m.id, 'family_id', m.family_id, 'user_id', m.user_id,
      'display_name', m.display_name, 'icon', m.icon, 'role', m.role, 'created_at', m.created_at)
    from public.members m where m.id = (p_result #>> '{member,id}')::uuid);
$$;

-- 変更前の role・user_id・family_id・client_id
create temp table before_fixed as
  select id, role, user_id, family_id, client_id, created_at from public.members;

-- 大人が自分・もう 1 人の大人・子どもを変える -------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a1');
select set_config('t.self', public.update_member('e0103200-0000-4000-8000-0000000000a1', E'　パパ\t', 'preset5')::text, true);
select set_config('t.other', public.update_member('e0103200-0000-4000-8000-0000000000a2', 'ママ', 'preset6')::text, true);
select set_config('t.child', public.update_member('e0103200-0000-4000-8000-0000000000a3', 'あいうえおかきくけこ', 'preset7')::text, true);
reset role;

select is(current_setting('t.self')::jsonb ->> 'outcome', 'updated', 'adult updates self: updated');
select is(current_setting('t.other')::jsonb ->> 'outcome', 'updated', 'adult updates another adult: updated');
select is(current_setting('t.child')::jsonb ->> 'outcome', 'updated', 'adult updates a child (10 full-width characters): updated');
select results_eq(
  $$ select display_name, icon from public.members where id in (
       'e0103200-0000-4000-8000-0000000000a1', 'e0103200-0000-4000-8000-0000000000a2',
       'e0103200-0000-4000-8000-0000000000a3') order by id $$,
  $$ values ('パパ'::text, 'preset5'::text), ('ママ'::text, 'preset6'::text),
            ('あいうえおかきくけこ'::text, 'preset7'::text) $$,
  'rows hold the trimmed names and new icons'
);
select ok(pg_temp.matches_row(current_setting('t.self')::jsonb), 'returned member matches the row (self)');
select ok(pg_temp.matches_row(current_setting('t.other')::jsonb), 'returned member matches the row (other adult)');
select ok(pg_temp.matches_row(current_setting('t.child')::jsonb), 'returned member matches the row (child)');
select is(
  (select count(*)::int from public.members m join before_fixed b using (id)
   where m.role is distinct from b.role or m.user_id is distinct from b.user_id
      or m.family_id is distinct from b.family_id or m.client_id is distinct from b.client_id
      or m.created_at is distinct from b.created_at),
  0, 'role, user_id, family_id, client_id and created_at are unchanged'
);

-- 同じ値で再送 ---------------------------------------------------------------
select set_config('t.digest', pg_temp.members_digest(), true);
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a1');
select set_config('t.same', public.update_member('e0103200-0000-4000-8000-0000000000a3', ' あいうえおかきくけこ ', 'preset7')::text, true);
reset role;
select is(current_setting('t.same')::jsonb ->> 'outcome', 'unchanged', 'same values: unchanged');
select ok(pg_temp.matches_row(current_setting('t.same')::jsonb), 'unchanged: returned member matches the row');
select is(pg_temp.members_digest(), current_setting('t.digest'), 'unchanged: rows are not changed');

-- 名前だけ・アイコンだけの変更も updated
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a2');
select set_config('t.name_only', public.update_member('e0103200-0000-4000-8000-0000000000a3', 'kid', 'preset7')::text, true);
select set_config('t.icon_only', public.update_member('e0103200-0000-4000-8000-0000000000a3', 'kid', 'preset3')::text, true);
reset role;
select is(
  array[current_setting('t.name_only')::jsonb ->> 'outcome', current_setting('t.icon_only')::jsonb ->> 'outcome'],
  array['updated', 'updated'], 'name-only and icon-only changes are updated (by the other adult)'
);

-- 権限 -----------------------------------------------------------------------
select set_config('t.digest', pg_temp.members_digest(), true);
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000b1');
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'hack', 'preset1') $$),
  '42501 not_family_member', 'adult of another family: 42501'
);
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000ff');
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'hack', 'preset1') $$),
  '42501 not_family_member', 'logged-in user in no family: 42501'
);
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a1');
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000ee', 'hack', 'preset1') $$),
  '42501 not_family_member', 'unknown member id: 42501'
);
reset role;

set local role anon;
select set_config('t.anon', pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'hack', 'preset1') $$), true);
reset role;
select is(current_setting('t.anon'), '42501 permission denied for function update_member', 'anon: 42501 (no EXECUTE)');
select is(pg_temp.members_digest(), current_setting('t.digest'), 'permission errors: rows are not changed');

-- 値の検査 -------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a1');
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', E' 　\t\n', 'preset1') $$),
  'SC011 invalid_value display_name', 'whitespace-only name: SC011 display_name'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', '12345678901', 'preset1') $$),
  'SC011 invalid_value display_name', '11-character name: SC011 display_name'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'ok', 'preset0') $$),
  'SC011 invalid_value icon', 'icon preset0: SC011 icon'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'ママ', 'preset1') $$),
  'SC012 duplicate_display_name', 'same name as another member of the family: SC012'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', E'　ママ ', 'preset1') $$),
  'SC012 duplicate_display_name', 'same name after trimming: SC012'
);
select is(
  pg_temp.error_of($$ select public.update_member(null, 'ok', 'preset1') $$),
  '22023 invalid_argument', 'null member: 22023'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', null, 'preset1') $$),
  '22023 invalid_argument', 'null name: 22023'
);
select is(
  pg_temp.error_of($$ select public.update_member('e0103200-0000-4000-8000-0000000000a3', 'ok', null) $$),
  '22023 invalid_argument', 'null icon: 22023'
);
reset role;
select is(pg_temp.members_digest(), current_setting('t.digest'), 'value errors: rows are not changed');

-- 別家族と同じ名前は成功
set local role authenticated;
select pg_temp.sign_in('e0103100-0000-4000-8000-0000000000a1');
select set_config('t.cross', public.update_member('e0103200-0000-4000-8000-0000000000a3', 'shared', 'preset3')::text, true);
reset role;
select is(current_setting('t.cross')::jsonb ->> 'outcome', 'updated', 'same name as a member of another family: updated');

-- 関数の属性 -----------------------------------------------------------------
select is(
  (select has_function_privilege('authenticated', 'public.update_member(uuid, text, text)', 'EXECUTE')
     and not has_function_privilege('anon', 'public.update_member(uuid, text, text)', 'EXECUTE')
     and not has_function_privilege('public', 'public.update_member(uuid, text, text)', 'EXECUTE')),
  true, 'update_member: EXECUTE for authenticated only'
);
select ok(
  (select p.prosecdef and exists (select 1 from unnest(p.proconfig) c where c like 'search\_path=%')
     and p.provolatile = 'v'
   from pg_proc p where p.oid = 'public.update_member(uuid, text, text)'::regprocedure),
  'update_member: security definer, volatile, search_path set'
);
select ok(
  not has_function_privilege('authenticated', 'private.member_result(text, public.members)', 'EXECUTE')
  and not has_function_privilege('anon', 'private.member_result(text, public.members)', 'EXECUTE'),
  'private.member_result: no EXECUTE for authenticated and anon'
);

-- (d) 列・制約
select col_is_unique('public', 'members', 'client_id', 'members.client_id is unique');
select col_is_null('public', 'members', 'client_id', 'members.client_id is nullable');
select ok(
  pg_temp.error_of($$ insert into public.members (family_id, display_name, icon, role)
    values ('e0103000-0000-4000-8000-00000000000a', 'adult 1x', 'preset1', 'child'),
           ('e0103000-0000-4000-8000-00000000000a', 'adult 1x', 'preset1', 'child') $$)
    like '23505 % "members_family_id_display_name_key" %',
  'members has unique (family_id, display_name)'
);

select * from finish();
rollback;
