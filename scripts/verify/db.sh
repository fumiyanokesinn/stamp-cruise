#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/supabase/config.toml" ] || skip db "supabase/config.toml なし"
need supabase db
with_lock db db "$@"
cd "$ROOT"
supabase status >/dev/null 2>&1 || supabase start >/dev/null || result db FAIL "supabase start 失敗（Docker 起動を確認）"
log="$ROOT/artifacts/db-reset.log"; mkdir -p "$ROOT/artifacts"
supabase db reset --local >"$log" 2>&1 || { tail -20 "$log"; result db FAIL "migrations 適用失敗"; }
if [ "${BUILD_ONLY:-0}" = 1 ]; then result db PASS "migrations 適用のみ"; fi
if [ -n "$(find supabase/tests -name '*.sql' 2>/dev/null | head -1)" ]; then
  # supabase/tests 配下（acceptance/ を含む）を全部回す
  supabase test db $(find supabase/tests -name '*.sql' | sort) 2>&1 | tail -40; rc=${PIPESTATUS[0]}
  [ "$rc" = 0 ] && result db PASS || result db FAIL "pgTAP 失敗"
else
  result db PASS "テストファイルなし（migrations 適用のみ）"
fi
