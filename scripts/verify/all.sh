#!/usr/bin/env bash
# 合格判定の唯一の定義。各領域の終了コードと RESULT 行の両方を見る。SKIP は一覧に出す（PASS 扱いしない）。
# 領域: static db functions core app e2e assets（ios/ が無ければ app・e2e は SKIP）
set -uo pipefail
source "$(dirname "$0")/lib.sh"
log="$ROOT/artifacts/verify.log"; mkdir -p "$ROOT/artifacts"; : > "$log"; bad=0
for s in static db functions core app e2e assets; do
  echo "== $s"; "$ROOT/scripts/verify/$s.sh" > >(tee "$ROOT/artifacts/verify-$s.log") 2>&1; rc=$?; sleep 0.2
  line=$(grep '^RESULT ' "$ROOT/artifacts/verify-$s.log" | tail -1)
  if [ -z "$line" ]; then line="RESULT $s FAIL 異常終了（rc=${rc}、RESULT 行なし）"; fi
  if [ $rc != 0 ] && [[ "$line" != *" FAIL"* ]]; then line="RESULT $s FAIL rc=$rc"; fi
  echo "$line" >> "$log"; [[ "$line" == *" FAIL"* ]] && bad=1
done
echo; echo "== summary"; cat "$log"
[ $bad = 0 ] && echo "VERIFY: PASS (SKIP は上の一覧を参照)" || { echo "VERIFY: FAIL"; exit 1; }
