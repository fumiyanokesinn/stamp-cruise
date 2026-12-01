#!/usr/bin/env bash
# 本番 DB にマイグレーションを反映する（ship.sh から呼ばれる）。usage: db-push.sh <承認 sha>
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 1 ] || die "usage: db-push.sh <sha>"
require_pmo_checkout; require_kind "$1" db-push
git fetch -q origin; git diff --quiet origin/main "$1" || die "origin/main が承認 SHA と一致しない"
source "$ROOT/config/release.env"; [ -n "${SUPABASE_PROJECT_REF:-}" ] || die "SUPABASE_PROJECT_REF が未設定（E-050）"
load_cred stamp-cruise-supabase-token; export SUPABASE_ACCESS_TOKEN="$ADMIN_PASSWORD"
load_cred stamp-cruise-supabase-db;    export SUPABASE_DB_PASSWORD="$ADMIN_PASSWORD"
supabase link --project-ref "$SUPABASE_PROJECT_REF" >/dev/null   # パスワードは環境変数から（引数に渡さない）
supabase db push --linked
echo "[db-push] done ${1:0:8}"
