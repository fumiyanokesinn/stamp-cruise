#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/supabase/config.toml" ] || skip db-start "supabase/config.toml なし"
cd "$ROOT" && (supabase status >/dev/null 2>&1 || supabase start) && result db-start PASS
