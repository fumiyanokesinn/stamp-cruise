#!/usr/bin/env bash
# archive して TestFlight にアップロードする。usage: testflight.sh <A-id>
# 未検証: E-050（証明書・App Store Connect API キー整備）で実地確認する
source "$(dirname "$0")/lib.sh"
[ $# = 1 ] || die "usage: testflight.sh <A-id>"
check_approval "$1" testflight
check_main_matches
source "$ROOT/config/release.env"
load_cred stamp-cruise-asc   # ADMIN_USER="<KeyID>:<IssuerID>"、ADMIN_PASSWORD=.p8 の base64
key_id="${ADMIN_USER%%:*}"; issuer="${ADMIN_USER##*:}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; chmod 700 "$tmp"
echo "$ADMIN_PASSWORD" | base64 -d > "$tmp/AuthKey.p8"
cd "$ROOT" && git checkout -q --detach origin/main && make gen >/dev/null
build=$(git rev-list --count HEAD)
xcodebuild archive -project ios/StampCruise.xcodeproj -scheme StampCruise -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$tmp/app.xcarchive" CURRENT_PROJECT_VERSION="$build" \
  -allowProvisioningUpdates -authenticationKeyPath "$tmp/AuthKey.p8" \
  -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer" -quiet
xcodebuild -exportArchive -archivePath "$tmp/app.xcarchive" -exportOptionsPlist "$ROOT/config/ExportOptions.plist" \
  -exportPath "$tmp/export" -allowProvisioningUpdates -authenticationKeyPath "$tmp/AuthKey.p8" \
  -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer"
echo "[release] uploaded build $build ($1, ${APPROVED_SHA:0:8})"
