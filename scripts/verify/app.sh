#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/ios/project.yml" ] || skip app "ios/project.yml なし"
"$ROOT/scripts/verify/gen.sh" >/dev/null || result app FAIL "xcodegen"
udid=$("$ROOT/scripts/verify/sim.sh") || result app FAIL "simulator 用意失敗"
cd "$ROOT/ios"
xcodebuild test -project StampCruise.xcodeproj -scheme StampCruise \
  -destination "id=$udid" -skip-testing:StampCruiseUITests -skip-testing:StampCruiseAcceptanceTests -quiet 2>&1 | tail -30
[ "${PIPESTATUS[0]}" = 0 ] && result app PASS || result app FAIL "xcodebuild test"
