-- E-002-be: stamp RPC（受入条件 3〜8・14。D-200 / D-202）
-- now() はトランザクション内で固定なので、テストの「今日」と stamp の「今日」は一致する
begin;
create extension if not exists pgtap with schema extensions;
select plan(54);

-- 準備 -----------------------------------------------------------------------
-- 家族 A: 大人 1（…a1）・大人 2（…a2）・こども（…a3）。家族 B: 大人（…b1）
insert into auth.users (id, email) values
  ('e0023100-0000-4000-8000-0000000000a1', 'e002-stamp-a1@example.test'),
  ('e0023100-0000-4000-8000-0000000000a2', 'e002-stamp-a2@example.test'),
  ('e0023100-0000-4000-8000-0000000000b1', 'e002-stamp-b1@example.test'),
  ('e0023100-0000-4000-8000-0000000000ff', 'e002-stamp-nobody@example.test');

-- B は A と必ず日付がずれる設定（stamp が timezone・day_start_hour を固定値にしていないことを見る）
insert into public.families (id, name, timezone, day_start_hour) values
  ('e0023000-0000-4000-8000-00000000000a', 'stamp A', 'Asia/Tokyo', 4),
  ('e0023000-0000-4000-8000-00000000000b', 'stamp B', 'Etc/GMT+12', 23);

insert into public.members (id, family_id, user_id, display_name, icon, role) values
  ('e0023200-0000-4000-8000-0000000000a1', 'e0023000-0000-4000-8000-00000000000a',
   'e0023100-0000-4000-8000-0000000000a1', 'adult 1', 'preset1', 'adult'),
  ('e0023200-0000-4000-8000-0000000000a2', 'e0023000-0000-4000-8000-00000000000a',
   'e0023100-0000-4000-8000-0000000000a2', 'adult 2', 'preset2', 'adult'),
  ('e0023200-0000-4000-8000-0000000000a3', 'e0023000-0000-4000-8000-00000000000a',
   null, 'child', 'preset3', 'child'),
  ('e0023200-0000-4000-8000-0000000000b1', 'e0023000-0000-4000-8000-00000000000b',
   'e0023100-0000-4000-8000-0000000000b1', 'adult B', 'preset4', 'adult');

-- …01 全員担当 / …02 大人 1 だけ / …03 アーカイブ済み（大人 1） / …0b 家族 B
insert into public.routines (id, family_id, title, icon, sort_order, archived_at) values
  ('e0023300-0000-4000-8000-000000000001', 'e0023000-0000-4000-8000-00000000000a', 'everyone', 'drop', 1, null),
  ('e0023300-0000-4000-8000-000000000002', 'e0023000-0000-4000-8000-00000000000a', 'adult 1', 'book', 2, null),
  ('e0023300-0000-4000-8000-000000000003', 'e0023000-0000-4000-8000-00000000000a', 'archived', 'book', 3, now()),
  ('e0023300-0000-4000-8000-00000000000b', 'e0023000-0000-4000-8000-00000000000b', 'family B', 'drop', 1, null),
  -- E-012-be-1: 押される人が全達成にならないよう、まだ押さない今日のやること（A: …04 を大人 2・こどもが担当、B: …0c を大人 B が担当）
  ('e0023300-0000-4000-8000-000000000004', 'e0023000-0000-4000-8000-00000000000a', 'unstamped A', 'drop', 4, null),
  ('e0023300-0000-4000-8000-00000000000c', 'e0023000-0000-4000-8000-00000000000b', 'unstamped B', 'drop', 2, null);

insert into public.routine_assignees (family_id, routine_id, member_id)
select r.family_id, r.id, m.id
from public.routines r
join public.members m on m.family_id = r.family_id
where r.id in ('e0023300-0000-4000-8000-000000000001', 'e0023300-0000-4000-8000-00000000000b')
   or (r.id in ('e0023300-0000-4000-8000-000000000002', 'e0023300-0000-4000-8000-000000000003')
       and m.id = 'e0023200-0000-4000-8000-0000000000a1')
   or (r.id = 'e0023300-0000-4000-8000-000000000004'
       and m.id in ('e0023200-0000-4000-8000-0000000000a2', 'e0023200-0000-4000-8000-0000000000a3'))
   or (r.id = 'e0023300-0000-4000-8000-00000000000c' and m.id = 'e0023200-0000-4000-8000-0000000000b1');

-- 2 家族の stamps・台帳・残高のまとめ（RLS に隠されないよう postgres で呼ぶ）
create function pg_temp.snapshot() returns text language sql as $$
  select string_agg(format('%s stamps=%s ledger=%s balance=%s', f.name,
      (select count(*) from public.stamps s where s.family_id = f.id),
      (select count(*) from public.energy_ledger l where l.family_id = f.id),
      (select st.energy_balance from public.family_state st where st.family_id = f.id)), ' / ' order by f.name)
  from public.families f
  where f.id in ('e0023000-0000-4000-8000-00000000000a', 'e0023000-0000-4000-8000-00000000000b');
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

create function pg_temp.sign_in(p_user_id uuid) returns text language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
$$;

-- AC3: 押印 ------------------------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000a1');
select set_config('t.today', public.family_today('e0023000-0000-4000-8000-00000000000a', now())::text, true);

-- 大人 1 が子どもの分を押す
select set_config('t.child', public.stamp(
  'e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a3',
  current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001')::text, true);
reset role;

select is(current_setting('t.child')::jsonb ->> 'outcome', 'created', 'AC3: adult stamps for a child');
select is((current_setting('t.child')::jsonb ->> 'energy_added')::int, 1, 'AC3: energy_added is 1');
select is((current_setting('t.child')::jsonb ->> 'energy_balance')::int, 1, 'AC3: returned balance is 1');
select is(
  (select energy_balance from public.family_state where family_id = 'e0023000-0000-4000-8000-00000000000a'),
  1, 'AC3: family_state balance is increased by 1'
);
select results_eq(
  $$ select routine_id, member_id, date, client_id, created_by from public.stamps
     where family_id = 'e0023000-0000-4000-8000-00000000000a' $$,
  $$ values ('e0023300-0000-4000-8000-000000000001'::uuid, 'e0023200-0000-4000-8000-0000000000a3'::uuid,
             current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001'::uuid,
             'e0023200-0000-4000-8000-0000000000a1'::uuid) $$,
  'AC3: one stamp row, created_by is the caller member'
);
select results_eq(
  $$ select amount, reason, ref_id from public.energy_ledger
     where family_id = 'e0023000-0000-4000-8000-00000000000a' $$,
  $$ values (1, 'stamp'::text, (current_setting('t.child')::jsonb #>> '{stamp,id}')::uuid) $$,
  'AC3: one ledger row of +1 referring to the stamp'
);
select is(
  current_setting('t.child')::jsonb -> 'stamp',
  (select to_jsonb(s) from public.stamps s where s.client_id = 'e0023400-0000-4000-8000-000000000001'),
  'AC3: returned stamp matches the stored row'
);

-- 大人 1 が大人 2 の分を押す
set local role authenticated;
select set_config('t.adult', public.stamp(
  'e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a2',
  current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000002')::text, true);
reset role;

select is(current_setting('t.adult')::jsonb ->> 'outcome', 'created', 'AC3: adult stamps for another adult');
select is((current_setting('t.adult')::jsonb ->> 'energy_balance')::int, 2, 'AC3: returned balance is 2');
select is(
  current_setting('t.adult')::jsonb #>> '{stamp,created_by}',
  'e0023200-0000-4000-8000-0000000000a1', 'AC3: created_by is the caller, not the stamped member'
);
select is(
  pg_temp.snapshot(),
  'stamp A stamps=2 ledger=2 balance=2 / stamp B stamps=0 ledger=0 balance=0',
  'AC3: only family A changed'
);

-- AC4: 再送 ------------------------------------------------------------------
select set_config('t.before', pg_temp.snapshot(), true);
set local role authenticated;
select set_config('t.replay', public.stamp(
  'e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a3',
  current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001')::text, true);
reset role;

select is(current_setting('t.replay')::jsonb ->> 'outcome', 'replayed', 'AC4: same client_id and arguments is replayed');
select is((current_setting('t.replay')::jsonb ->> 'energy_added')::int, 0, 'AC4: replay adds no energy');
select is((current_setting('t.replay')::jsonb ->> 'energy_balance')::int, 2, 'AC4: replay returns the current balance');
select is(
  current_setting('t.replay')::jsonb -> 'stamp', current_setting('t.child')::jsonb -> 'stamp',
  'AC4: replay returns the first stamp'
);
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC4: replay writes nothing');

-- 日付が変わった後の再送: 過去日の押印を直接置いて、同じ引数で呼ぶ
insert into public.stamps (family_id, routine_id, member_id, date, client_id, created_by) values
  ('e0023000-0000-4000-8000-00000000000a', 'e0023300-0000-4000-8000-000000000002',
   'e0023200-0000-4000-8000-0000000000a1', current_setting('t.today')::date - 3,
   'e0023400-0000-4000-8000-000000000003', 'e0023200-0000-4000-8000-0000000000a1');
select set_config('t.before', pg_temp.snapshot(), true);
set local role authenticated;
select set_config('t.late', public.stamp(
  'e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a1',
  current_setting('t.today')::date - 3, 'e0023400-0000-4000-8000-000000000003')::text, true);
reset role;

select is(current_setting('t.late')::jsonb ->> 'outcome', 'replayed', 'AC4: replay after the day changed is still replayed');
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC4: late replay writes nothing');

-- AC5: 同じ組に別の client_id ------------------------------------------------
select set_config('t.before', pg_temp.snapshot(), true);
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000a2');
select set_config('t.dup', public.stamp(
  'e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a3',
  current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000004')::text, true);
reset role;

select is(current_setting('t.dup')::jsonb ->> 'outcome', 'duplicate', 'AC5: another client_id on the same pair is duplicate');
select is((current_setting('t.dup')::jsonb ->> 'energy_added')::int, 0, 'AC5: duplicate adds no energy');
select is((current_setting('t.dup')::jsonb ->> 'energy_balance')::int, 2, 'AC5: duplicate returns the current balance');
select is(
  current_setting('t.dup')::jsonb -> 'stamp', current_setting('t.child')::jsonb -> 'stamp',
  'AC5: duplicate returns the existing stamp with its client_id and created_by'
);
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC5: duplicate writes nothing');

-- AC6: client_id の使い回し --------------------------------------------------
select set_config('t.before', pg_temp.snapshot(), true);
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000a1');

select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a3',
       current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001') $$,
  'SC003', 'client_id_conflict', 'AC6: client_id reused for another routine'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001') $$,
  'SC003', 'client_id_conflict', 'AC6: client_id reused for another member'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a3',
       current_setting('t.today')::date - 1, 'e0023400-0000-4000-8000-000000000001') $$,
  'SC003', 'client_id_conflict', 'AC6: client_id reused for another date (checked before not_today)'
);
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000b1');
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-00000000000b', 'e0023200-0000-4000-8000-0000000000b1',
       public.family_today('e0023000-0000-4000-8000-00000000000b'), 'e0023400-0000-4000-8000-000000000001') $$,
  'SC003', 'client_id_conflict', 'AC6: client_id used by another family'
);
reset role;
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC6: client_id conflicts write nothing');

-- AC7: 今日以外 --------------------------------------------------------------
select set_config('t.before', pg_temp.snapshot(), true);
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000a1');

select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a1',
       public.family_today('e0023000-0000-4000-8000-00000000000a', now()) - 1, gen_random_uuid()) $$,
  'SC001', 'not_today', 'AC7: yesterday is rejected'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a1',
       public.family_today('e0023000-0000-4000-8000-00000000000a', now()) + 1, gen_random_uuid()) $$,
  'SC001', 'not_today', 'AC7: tomorrow is rejected'
);
reset role;
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC7: other dates write nothing');

-- AC8: 押せない組 ------------------------------------------------------------
set local role authenticated;

select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000002',
    'e0023200-0000-4000-8000-0000000000a2', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable not_assignee', 'AC8: a member who is not an assignee'
);
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000003',
    'e0023200-0000-4000-8000-0000000000a1', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable routine_archived', 'AC8: an archived routine'
);
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000001',
    'e0023200-0000-4000-8000-0000000000b1', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable member_not_in_family', 'AC8: a member of another family'
);
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000001',
    'e0023200-0000-4000-8000-0000000000ff', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable member_not_in_family', 'AC8: an unknown member'
);
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000003',
    'e0023200-0000-4000-8000-0000000000b1', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable member_not_in_family', 'AC8: detail order, member_not_in_family before routine_archived'
);
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000003',
    'e0023200-0000-4000-8000-0000000000a2', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable routine_archived', 'AC8: detail order, routine_archived before not_assignee'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-00000000000b', 'e0023200-0000-4000-8000-0000000000b1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '42501', 'not_family_member', 'AC8: a routine of another family'
);
reset role;
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC8: unassignable pairs write nothing');

-- 押印済みでも、アーカイブ後の別 client_id は duplicate ではなく SC002
update public.routines set archived_at = now() where id = 'e0023300-0000-4000-8000-000000000001';
set local role authenticated;
select is(
  pg_temp.error_of($$ select public.stamp('e0023300-0000-4000-8000-000000000001',
    'e0023200-0000-4000-8000-0000000000a3', current_setting('t.today')::date, gen_random_uuid()) $$),
  'SC002 not_assignable routine_archived', 'AC8: archived routine is checked before duplicate'
);
reset role;
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC8: archived stamped pair writes nothing');

-- AC9: 家族チェックと引数 ----------------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000b1');
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '42501', 'not_family_member', 'AC9: a user of another family'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000001', 'e0023200-0000-4000-8000-0000000000a3',
       current_setting('t.today')::date, 'e0023400-0000-4000-8000-000000000001') $$,
  '42501', 'not_family_member', 'AC9: another family cannot replay a stamp'
);
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000ff');
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '42501', 'not_family_member', 'AC9: a user without a family'
);
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000a1');
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-0000000000ff', 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '42501', 'not_family_member', 'AC9: an unknown routine'
);
select throws_ok(
  $$ select public.stamp(null, 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '22023', 'invalid_argument', 'AC9: null p_routine_id'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', null,
       current_setting('t.today')::date, gen_random_uuid()) $$,
  '22023', 'invalid_argument', 'AC9: null p_member_id'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a1',
       null, gen_random_uuid()) $$,
  '22023', 'invalid_argument', 'AC9: null p_date'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-000000000002', 'e0023200-0000-4000-8000-0000000000a1',
       current_setting('t.today')::date, null) $$,
  '22023', 'invalid_argument', 'AC9: null p_client_id'
);
reset role;
select is(pg_temp.snapshot(), current_setting('t.before'), 'AC9: rejected calls write nothing');

-- AC7: 「今日」は家族の設定で決まる -------------------------------------------
set local role authenticated;
select pg_temp.sign_in('e0023100-0000-4000-8000-0000000000b1');
select isnt(
  public.family_today('e0023000-0000-4000-8000-00000000000b'), current_setting('t.today')::date,
  'AC7: family B has a different today from family A'
);
select throws_ok(
  $$ select public.stamp('e0023300-0000-4000-8000-00000000000b', 'e0023200-0000-4000-8000-0000000000b1',
       current_setting('t.today')::date, gen_random_uuid()) $$,
  'SC001', 'not_today', 'AC7: today of another timezone setting is rejected'
);
select is(
  public.stamp('e0023300-0000-4000-8000-00000000000b', 'e0023200-0000-4000-8000-0000000000b1',
    public.family_today('e0023000-0000-4000-8000-00000000000b'), gen_random_uuid()) ->> 'outcome',
  'created', 'AC7: stamp accepts today of the family settings'
);
reset role;

-- AC14: 台帳と残高（過去日の直接 INSERT は台帳も残高も動かさない） ----------
select results_eq(
  $$ select f.name, st.energy_balance,
       (select coalesce(sum(l.amount), 0)::int from public.energy_ledger l where l.family_id = f.id)
     from public.families f
     join public.family_state st on st.family_id = f.id
     where f.id in ('e0023000-0000-4000-8000-00000000000a', 'e0023000-0000-4000-8000-00000000000b')
     order by f.name $$,
  $$ values ('stamp A'::text, 2, 2), ('stamp B'::text, 1, 1) $$,
  'AC14: sum of ledger equals energy_balance for each family'
);

select * from finish();
rollback;
