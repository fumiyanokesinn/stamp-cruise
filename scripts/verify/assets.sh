#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
ls "$ROOT"/assets/export/*.usdz >/dev/null 2>&1 || skip assets "assets/export/*.usdz なし"
bad=0
for f in "$ROOT"/assets/export/*.usdz; do
  sz=$(stat -f %z "$f"); [ "$sz" -le $((8*1024*1024)) ] || { echo "too large: $f ($sz)"; bad=1; }
done
[ $bad = 0 ] && result assets PASS || result assets FAIL "サイズ超過"
