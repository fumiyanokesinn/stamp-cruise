#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/ios/project.yml" ] || skip gen "ios/project.yml なし"
cd "$ROOT/ios" && xcodegen generate --quiet && result gen PASS
