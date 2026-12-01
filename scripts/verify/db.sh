#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/supabase/config.toml" ] || skip db "supabase/config.toml なし"
need supabase db
cd "$ROOT"
supabase status >/dev/null 2>&1 || supabase start >/dev/null || result db FAIL "supabase start 失敗（Docker 起動を確認）"
supabase db reset --local >/tmp/sc-db-reset.log 2>&1 || { tail -20 /tmp/sc-db-reset.log; result db FAIL "migrations 適用失敗"; }
if ls supabase/tests/*.sql >/dev/null 2>&1; then
  supabase test db 2>&1 | tail -40; rc=${PIPESTATUS[0]}
  [ "$rc" = 0 ] && result db PASS || result db FAIL "pgTAP 失敗"
else
  result db PASS "テストファイルなし（migrations 適用のみ）"
fi
