#!/usr/bin/env bash
# ios/tools の型チェック・書式の検査・テスト
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
find ios/tools/devices -name '*.ts' -print0 | xargs -0 deno check --no-config --no-lock
deno fmt --no-config --check --ignore=ios/tools/devices/testdata ios/tools/devices
deno test --no-config --no-lock --allow-all ios/tools/
