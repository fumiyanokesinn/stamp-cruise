#!/usr/bin/env bash
# ios/tools の型チェックとテスト
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
find ios/tools/devices -name '*.ts' -print0 | xargs -0 deno check --no-config --no-lock
deno test --no-config --no-lock --allow-all ios/tools/
