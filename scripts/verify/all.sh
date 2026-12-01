#!/usr/bin/env bash
# 合格判定の唯一の定義。FAIL が1つでもあれば exit 1。SKIP は一覧に出す（PASS 扱いしない）
set -uo pipefail
source "$(dirname "$0")/lib.sh"
log="$ROOT/artifacts/verify.log"; mkdir -p "$ROOT/artifacts"; : > "$log"
for s in static db functions core app assets; do
  echo "== $s"; "$ROOT/scripts/verify/$s.sh" 2>&1 | tee -a "$log"
done
echo; echo "== summary"; grep '^RESULT' "$log"
grep -q '^RESULT [a-z]* FAIL' "$log" && { echo "VERIFY: FAIL"; exit 1; }
echo "VERIFY: PASS (SKIP は上の一覧を参照)"
