#!/usr/bin/env bash
# UI テストを実行し、XCTAttachment のスクリーンショットを artifacts/screenshots/ に書き出す
set -uo pipefail
source "$(dirname "$0")/lib.sh"
[ -f "$ROOT/ios/project.yml" ] || skip e2e "ios/project.yml なし"
"$ROOT/scripts/verify/gen.sh" >/dev/null || result e2e FAIL "xcodegen"
with_lock sim e2e "$@"
udid=$("$ROOT/scripts/verify/sim.sh") || result e2e FAIL "simulator 用意失敗"
out="$ROOT/artifacts"; rm -rf "$out/e2e.xcresult" "$out/screenshots"; mkdir -p "$out/screenshots"
cd "$ROOT/ios"
xcodebuild test -project StampCruise.xcodeproj -scheme StampCruise -destination "id=$udid" \
  -only-testing:StampCruiseUITests $( [ -d StampCruiseAcceptanceTests ] && echo -only-testing:StampCruiseAcceptanceTests ) \
  -resultBundlePath "$out/e2e.xcresult" -quiet 2>&1 | tail -30
rc=${PIPESTATUS[0]}
xcrun xcresulttool export attachments --path "$out/e2e.xcresult" --output-path "$out/screenshots" >/dev/null 2>&1 || true
n=$(find "$out/screenshots" -name '*.png' | wc -l | tr -d ' ')
echo "screenshots: $n files in artifacts/screenshots/"
[ "$rc" = 0 ] || result e2e FAIL "UI テスト失敗"
[ "$n" -gt 0 ] || result e2e FAIL "スクリーンショット 0 枚（UI テストで XCTAttachment を keepAlways で付ける）"
result e2e PASS "$n screenshots"
