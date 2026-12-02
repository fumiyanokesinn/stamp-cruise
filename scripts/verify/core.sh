#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
P="$ROOT/ios/Packages/StampCore"
[ -f "$P/Package.swift" ] || skip core "StampCore なし"
if [ "${BUILD_ONLY:-0}" = 1 ]; then cd "$P" && swift build 2>&1 | tail -25; [ "${PIPESTATUS[0]}" = 0 ] && result core PASS "build のみ" || result core FAIL "swift build"; fi
cd "$P" && swift test 2>&1 | tail -25; [ "${PIPESTATUS[0]}" = 0 ] && result core PASS || result core FAIL "swift test"
