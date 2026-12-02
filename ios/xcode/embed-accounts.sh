#!/usr/bin/env bash
# D-306 (a): Release のときだけ ios/accounts.local.json をアプリの中に accounts.json として写す。
# DEBUG では何もしない（前の Release の残りもアプリから消す）。値は出力しない。
set -euo pipefail

dest="${TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH}/accounts.json"

if [ "${CONFIGURATION}" != "Release" ]; then
  rm -f "$dest"
  exit 0
fi

src="${SRCROOT}/accounts.local.json"
if [ ! -f "$src" ]; then
  echo "error: ios/accounts.local.json がありません。アカウントのファイルを用意してからもう一度" >&2
  exit 1
fi

mkdir -p "$(dirname "$dest")"
cp "$src" "$dest"
