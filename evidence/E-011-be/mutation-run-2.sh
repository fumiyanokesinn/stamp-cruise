#!/bin/bash
# 10-12 は JSON を読める形で流し直す。17-18 は壊した関数を保存して同時編集のテストを流し、最後に DB を作り直して戻す
S=/private/tmp/claude-501/-Users-user-orca-workspaces-stamp-cruise-e-011-be-qa/53147eea-390f-4ac0-bc5e-9ea9cd421b0d/scratchpad
cd /Users/user/orca/workspaces/stamp-cruise/e-011-be-qa || exit 1
trap 'supabase db reset --local > "$S/mut-restore.log" 2>&1; echo "restore exit=$?"' EXIT
supabase db reset --local > "$S/mut-reset.log" 2>&1 || exit 1
supabase test db "$S/mut/database/mount.sql" supabase/tests/acceptance/E-011_cases.sql > "$S/mut/cases-control.log" 2>&1
echo "control_cases $(grep -E '^Result:' "$S/mut/cases-control.log")"
for n in 10_month_end 11_count_off_by_one 12_week_starts_sunday; do
  supabase test db "$S/mut/database/mount.sql" "$S/mut/acceptance/$n.sql" > "$S/mut/$n.log" 2>&1
  echo "$n $(grep -E '^Result:' "$S/mut/$n.log") $(grep -cE '^# Failed test' "$S/mut/$n.log") failed, sql errors: $(grep -c 'ERROR:' "$S/mut/$n.log")"
done
supabase test db supabase/tests/acceptance/E-011_concurrency.sql > "$S/mut/conc-control.log" 2>&1
echo "control_concurrency $(grep -E '^Result:' "$S/mut/conc-control.log")"
for n in 17_no_lock_create 18_no_lock_update; do
  supabase db reset --local > "$S/mut-reset.log" 2>&1 || exit 1
  supabase test db "$S/mut/lock/$n.sql" > "$S/mut/$n-apply.log" 2>&1
  supabase test db supabase/tests/acceptance/E-011_concurrency.sql > "$S/mut/$n.log" 2>&1
  echo "$n apply: $(grep -E '^Result:' "$S/mut/$n-apply.log") / test: $(grep -E '^Result:' "$S/mut/$n.log") $(grep -cE '^# Failed test' "$S/mut/$n.log") failed"
done
