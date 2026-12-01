#!/usr/bin/env bash
# archive して TestFlight にアップロードする（ship.sh から呼ばれる）。usage: testflight.sh <承認 sha>
# 未検証: E-050（証明書・App Store Connect API キー整備）で実地確認する
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 1 ] || die "usage: testflight.sh <sha>"
require_pmo_checkout; require_kind "$1" testflight
check_released_sha "$1"
with_sha_worktree "$1"
load_cred stamp-cruise-asc   # ADMIN_USER="<KeyID>:<IssuerID>"、ADMIN_PASSWORD=.p8 の base64
key_id="${ADMIN_USER%%:*}"; issuer="${ADMIN_USER##*:}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"; git -C "$MAIN_CHECKOUT" worktree prune' EXIT; chmod 700 "$tmp"
printf '%s' "$ADMIN_PASSWORD" | base64 -d > "$tmp/AuthKey.p8"
make gen >/dev/null
build=$(git rev-list --count HEAD)
auth=(-allowProvisioningUpdates -authenticationKeyPath "$tmp/AuthKey.p8" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer")
xcodebuild archive -project ios/StampCruise.xcodeproj -scheme StampCruise -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$tmp/app.xcarchive" CURRENT_PROJECT_VERSION="$build" "${auth[@]}" -quiet
xcodebuild -exportArchive -archivePath "$tmp/app.xcarchive" -exportOptionsPlist ./config/ExportOptions.plist \
  -exportPath "$tmp/export" "${auth[@]}"
echo "[testflight] uploaded build $build (${1:0:8})"
