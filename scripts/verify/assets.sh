#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
D="${ASSETS_DIR:-$ROOT/assets/export}"
[ -d "$D" ] || skip assets "$D にファイルなし"
bad=0
count=0
while IFS= read -r -d '' f; do
  count=$((count + 1))
  if [[ "$f" != *.png ]]; then
    echo "PNG 以外の拡張子（D-015）: $f"; bad=1
    continue
  fi
  if [ "$(file -b --mime-type "$f")" != image/png ]; then
    echo "PNG 以外の MIME type: $f"; bad=1
    continue
  fi
  dimensions=$(sips -g pixelWidth -g pixelHeight "$f" 2>/dev/null)
  width=$(printf '%s\n' "$dimensions" | awk '$1 == "pixelWidth:" {print $2}')
  height=$(printf '%s\n' "$dimensions" | awk '$1 == "pixelHeight:" {print $2}')
  if [[ ! "$width" =~ ^[0-9]+$ || ! "$height" =~ ^[0-9]+$ ]]; then
    echo "画像寸法を取得できない: $f"; bad=1
  elif [ "$width" -gt 3840 ] || [ "$height" -gt 3840 ]; then
    echo "長辺が 3840px 超（${width}x${height}）: $f"; bad=1
  fi
  sz=$(stat -f %z "$f")
  if [ "$sz" -gt $((8*1024*1024)) ]; then
    echo "サイズが 8MB 超（${sz} bytes）: $f"; bad=1
  fi
done < <(find "$D" -mindepth 1 -name '.*' -prune -o -type f -print0)
[ "$count" -gt 0 ] || skip assets "$D にファイルなし（隠しファイルを除く）"
[ "$bad" = 0 ] && result assets PASS || result assets FAIL "PNG の形式・寸法・サイズ検査で不適合"
