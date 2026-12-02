#!/bin/bash
# 壊した関数でテストを流す（各ファイルはトランザクションの中で壊して rollback する）。DB を作り直してから流す
S=/private/tmp/claude-501/-Users-user-orca-workspaces-stamp-cruise-e-011-be-qa/53147eea-390f-4ac0-bc5e-9ea9cd421b0d/scratchpad
cd /Users/user/orca/workspaces/stamp-cruise/e-011-be-qa || exit 1
supabase db reset --local > "$S/mut-reset.log" 2>&1 || { echo RESET FAILED; exit 1; }
for f in "$S"/mut/acceptance/*.sql; do
  supabase test db "$f" > "$S/mut/$(basename "$f").log" 2>&1
  echo "$(basename "$f" .sql) exit=$? $(grep -E '^Result:|MUTATION NOT APPLIED' "$S/mut/$(basename "$f").log" | tr '\n' ' ') $(grep -cE '^# Failed test' "$S/mut/$(basename "$f").log") failed"
done
