#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
ASSETS_ROOT="${ASSETS_ROOT:-$ROOT/assets}"
[ -f "$ASSETS_ROOT/tools/check.ts" ] || skip assets "assets/tools/check.ts なし（E-030 未マージ）"
need deno assets
cd "$ROOT" || result assets FAIL "リポジトリへ移動できない"
# --allow-run の子プロセスは Deno の権限の外で動くため、ネットワークを止められない。
deno test --no-config --no-lock --no-prompt --no-remote --allow-read --allow-write --allow-run --allow-env "$ASSETS_ROOT/tools/" || result assets FAIL "deno test（assets/tools）"
output=$(deno run --no-config --no-lock --no-prompt --no-remote --allow-read "$ASSETS_ROOT/tools/check.ts" --assets "$ASSETS_ROOT" 2>&1)
rc=$?
printf "%s\n" "$output"
[ "$rc" = 0 ] || result assets FAIL "check.ts（終了コード ${rc}）"
[[ "$output" != *対象なし* ]] || skip assets "export 対象なし（assets/tools の deno test は PASS）"
result assets PASS
