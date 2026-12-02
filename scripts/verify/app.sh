#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/ios/project.yml" ] || skip app "ios/project.yml なし"
"$ROOT/scripts/verify/gen.sh" >/dev/null || result app FAIL "xcodegen"
if [ "${BUILD_ONLY:-0}" = 1 ]; then
  cd "$ROOT/ios" || result app FAIL "ios/ が無い"
  xcodebuild build -project StampCruise.xcodeproj -scheme StampCruise -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | tail -30
  [ "${PIPESTATUS[0]}" = 0 ] && result app PASS "build のみ" || result app FAIL "xcodebuild build"
fi
with_lock sim app "$@"
udid=$("$ROOT/scripts/verify/sim.sh") || result app FAIL "simulator 用意失敗"
cd "$ROOT/ios"
xb="$ROOT/artifacts/app.xcresult"; mkdir -p "$ROOT/artifacts"; rm -rf "$xb"
xcodebuild test -project StampCruise.xcodeproj -scheme StampCruise \
  -destination "id=$udid" -skip-testing:StampCruiseUITests -skip-testing:StampCruiseAcceptanceTests -resultBundlePath "$xb" -quiet 2>&1 | tail -30
xb_rc=${PIPESTATUS[0]}
summary_rc=1
tests_line=""
if [ -d "$xb" ]; then
  summary_out=$(xcrun xcresulttool get test-results summary --path "$xb" | "$ROOT/scripts/verify/xcresult-summary.sh")
  summary_rc=$?
  [ -z "$summary_out" ] || printf '%s\n' "$summary_out"
  tests_line=$(printf '%s\n' "$summary_out" | grep -m1 '^tests: ')
else
  echo "xcresult がありません: $xb" >&2
fi
[ "$xb_rc" = 0 ] || result app FAIL "xcodebuild test"
[ "$summary_rc" = 0 ] || result app FAIL "テスト件数 0 または結果が Passed でない${tests_line:+: ${tests_line}}"
result app PASS "$tests_line"
