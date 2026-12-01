#!/bin/sh
# devicectl・xcodebuild・xcodegen・security の差し替え。呼ばれた名前（リンク名）で動きを変える。
# 設定と呼び出しの記録は、リンクを置いたディレクトリ（テストごとの一時ディレクトリ）を使う。
dir=$(dirname "$0")
name=$(basename "$0")

# 呼び出し 1 回を 1 行に: 名前、cwd、引数（タブ区切り）
{
  printf '%s\t%s' "$name" "$(pwd -P)"
  for arg in "$@"; do printf '\t%s' "$arg"; done
  printf '\n'
} >>"$dir/calls.log"

# 画面に出てはいけない値を stdout・stderr に出す（security の stdout はプロファイル本体）
noise="noise-$name TESTTEAM01 TEST-UDID-0011 TEST-UDID-0021 00000000-0000-0000-0000-000000000011 Test Phone A test@example.com"
echo "$noise" >&2
[ "$name" = security ] || echo "$noise"

output=
device=
previous=
for arg in "$@"; do
  [ "$previous" = --json-output ] && output=$arg
  [ "$previous" = --device ] && device=$arg
  previous=$arg
done

if [ -f "$dir/$name.exit" ]; then exit "$(cat "$dir/$name.exit")"; fi

case "$name $1 $2" in
  "devicectl list devices") cp "$dir/list.json" "$output" ;;
  "devicectl device info") cp "$dir/lock.json" "$output" ;;
  "devicectl device install")
    cp "$dir/install-result.json" "$output"
    if grep -qx -- "$device" "$dir/install-fails" 2>/dev/null; then exit 1; fi
    ;;
  "security cms -D") cat "$dir/profile.plist" ;;
esac
