#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
ls -d "$ROOT"/supabase/functions/*/ >/dev/null 2>&1 || skip functions "supabase/functions なし"
need deno functions
cd "$ROOT/supabase/functions"
deno lint || result functions FAIL "deno lint"
deno check **/*.ts || result functions FAIL "deno check"
if ls **/*_test.ts >/dev/null 2>&1; then deno test -A || result functions FAIL "deno test"; fi
result functions PASS
