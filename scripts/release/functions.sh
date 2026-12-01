#!/usr/bin/env bash
# 本番に Edge Functions をデプロイする（ship.sh から呼ばれる）。usage: functions.sh <承認 sha>
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 1 ] || die "usage: functions.sh <sha>"
require_pmo_checkout; require_kind "$1" functions
git fetch -q origin; git diff --quiet origin/main "$1" || die "origin/main が承認 SHA と一致しない"
source "$ROOT/config/release.env"; [ -n "${SUPABASE_PROJECT_REF:-}" ] || die "SUPABASE_PROJECT_REF が未設定（E-050）"
load_cred stamp-cruise-supabase-token; export SUPABASE_ACCESS_TOKEN="$ADMIN_PASSWORD"
supabase functions deploy --project-ref "$SUPABASE_PROJECT_REF"
echo "[functions] done ${1:0:8}"
