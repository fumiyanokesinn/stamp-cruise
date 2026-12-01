#!/usr/bin/env bash
# 本番 DB にマイグレーションを反映する。usage: db-push.sh <A-id>
source "$(dirname "$0")/lib.sh"
[ $# = 1 ] || die "usage: db-push.sh <A-id>"
check_approval "$1" db-push
check_main_matches
source "$ROOT/config/release.env"
load_cred stamp-cruise-supabase-token; export SUPABASE_ACCESS_TOKEN="$ADMIN_PASSWORD"
load_cred stamp-cruise-supabase-db;    export SUPABASE_DB_PASSWORD="$ADMIN_PASSWORD"
cd "$ROOT" && git checkout -q --detach origin/main
supabase link --project-ref "$SUPABASE_PROJECT_REF" >/dev/null   # パスワードは環境変数 SUPABASE_DB_PASSWORD から読ませる（引数に渡さない)
supabase db push --linked
echo "[release] db-push done ($1, ${APPROVED_SHA:0:8})"
