#!/usr/bin/env bash
# 本番に Edge Functions をデプロイする。usage: functions-deploy.sh <A-id>
source "$(dirname "$0")/lib.sh"
[ $# = 1 ] || die "usage: functions-deploy.sh <A-id>"
check_approval "$1" functions
check_main_matches
source "$ROOT/config/release.env"
load_cred stamp-cruise-supabase-token; export SUPABASE_ACCESS_TOKEN="$ADMIN_PASSWORD"
cd "$ROOT" && git checkout -q --detach origin/main
supabase functions deploy --project-ref "$SUPABASE_PROJECT_REF"
echo "[release] functions deployed ($1, ${APPROVED_SHA:0:8})"
