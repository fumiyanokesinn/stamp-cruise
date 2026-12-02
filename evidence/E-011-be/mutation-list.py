import os, shutil
S='/private/tmp/claude-501/-Users-user-orca-workspaces-stamp-cruise-e-011-be-qa/53147eea-390f-4ac0-bc5e-9ea9cd421b0d/scratchpad/'
A='supabase/tests/acceptance/'
M=S+'mut/acceptance/'; os.makedirs(M,exist_ok=True); os.makedirs(S+'mut/database',exist_ok=True)
shutil.copy('supabase/tests/database/E-011_schedule_cases.json',S+'mut/database/')
# 名前, 関数, 元の文, 壊した文, 落ちるはずのテスト
MUT=[
 ('01_family_check_create','public.create_routine','if not public.is_family_member(p_family_id) then','if false then','rls'),
 ('02_family_check_archive','public.archive_routine','if v_family_id is null or not public.is_family_member(v_family_id) then','if v_family_id is null then','rls'),
 ('03_family_check_today','public.get_today','if not public.is_family_member(p_family_id) then','if false then','rls'),
 ('04_limit_51','public.create_routine',') >= 50 then',') >= 51 then','create'),
 ('05_replay_ignores_rule','public.create_routine','if v_existing.create_request = v_request then','if v_existing.create_request - \'\'rule\'\' = v_request - \'\'rule\'\' then','create'),
 ('06_update_keeps_assignees','public.update_routine','a.member_id <> all (p_assignee_ids)','false','update'),
 ('07_update_archived','public.update_routine','if v_routine.archived_at is not null then','if false then','update'),
 ('08_reorder_stale','public.reorder_routines','or cardinality(p_routine_ids) <> cardinality(v_current)','or false','reorder'),
 ('09_archive_again','public.archive_routine','if v_routine.archived_at is not null then','if false then','archive'),
 ('10_month_end','private.month_occurrence','least(p_month_day, v_last)','least(p_month_day, 28)','cases'),
 ('11_count_off_by_one','private.is_scheduled','v_index <= v_count','v_index <= v_count + 1','cases'),
 ('12_week_starts_sunday','private.is_scheduled','(p_date - (v_dow_date - 1))','(p_date - (v_dow_date % 7))','cases'),
 ('13_until_excluded','private.is_scheduled','p_date > v_until','p_date >= v_until','today_schedule'),
 ('14_day_start_order','public.get_today','then 1440 else 0 end','then 0 else 0 end','today_rows'),
 ('15_legacy_max_day','private.legacy_rule','select min(d::integer)','select max(d::integer)','migration'),
 ('16_interval_100','private.normalize_rule',"''interval'', 1, 99","''interval'', 1, 100",'rule'),
 ('17_no_lock_create','public.create_routine','for update;',';','concurrency'),
 ('18_no_lock_update','public.update_routine','for update;',';','concurrency'),
]
for name,fn,old,new,test in MUT:
    t=open(A+f'E-011_{test}.sql').read()
    old=old.replace("''","'"); new=new.replace("''","'")
    def lit(s): return "$q$"+s+"$q$"
    schema,f=fn.split('.')
    block=f"""begin;
do $mut$ declare v_def text; v_new text; begin
  select pg_get_functiondef(p.oid) into strict v_def from pg_proc p where p.pronamespace = '{schema}'::regnamespace and p.proname = '{f}';
  v_new := replace(v_def, {lit(old)}, {lit(new)});
  if v_new = v_def then raise exception 'MUTATION NOT APPLIED {name}'; end if;
  execute v_new;
end $mut$;
"""
    assert t.count('begin;\ncreate extension')==1
    if test=='concurrency':
        # 別の接続にも見えるように、同時編集だけは壊した関数を別の接続でコミットしない。この形では確かめられないので対象から外す
        continue
    open(M+f'{name}.sql','w').write(t.replace('begin;\ncreate extension',block+'create extension',1))
print(sorted(os.listdir(M)))
