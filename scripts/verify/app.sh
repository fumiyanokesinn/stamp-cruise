#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/ios/project.yml" ] || skip app "ios/project.yml なし"
"$ROOT/scripts/verify/gen.sh" >/dev/null || result app FAIL "xcodegen"
udid=$("$ROOT/scripts/verify/sim.sh") || result app FAIL "simulator 用意失敗"
cd "$ROOT/ios"
xb="$ROOT/artifacts/app.xcresult"; mkdir -p "$ROOT/artifacts"; rm -rf "$xb"
xcodebuild test -project StampCruise.xcodeproj -scheme StampCruise \
  -destination "id=$udid" -skip-testing:StampCruiseUITests -skip-testing:StampCruiseAcceptanceTests -resultBundlePath "$xb" -quiet 2>&1 | tail -30
xb_rc=${PIPESTATUS[0]}
summary_rc=1
if [ -d "$xb" ]; then
  xcrun xcresulttool get test-results summary --path "$xb" | "$ROOT/scripts/verify/xcresult-summary.sh"
  summary_rc=$?
else
  echo "xcresult がありません: $xb" >&2
fi
[ "$xb_rc" = 0 ] || result app FAIL "xcodebuild test"
[ "$summary_rc" = 0 ] || result app FAIL "テスト件数 0 または結果が Passed でない"
result app PASS
