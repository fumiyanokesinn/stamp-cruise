# shellcheck shell=bash
# 共通: 結果は "RESULT <領域> PASS|FAIL|SKIP <理由>" の1行で出す（all.sh が集計する）
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SIM_NAME="${SIM_NAME:-StampCruise iPhone}"
result() { echo "RESULT $1 $2 ${3:-}"; [ "$2" = FAIL ] && exit 1; exit 0; }
skip()   { result "$1" SKIP "$2"; }
need()   { command -v "$1" >/dev/null 2>&1 || result "$2" FAIL "missing tool: $1 (make doctor)"; }
# 共有資源のロックを持って自分を再実行する。使い方: with_lock <name> <area> "$@"（再入は SC_LOCK_HELD_<name> で防ぐ）
with_lock() {
  local name="$1" area="$2" held="SC_LOCK_HELD_$1"
  shift 2
  [ "${!held:-}" = 1 ] && return 0
  export "$held=1"
  exec python3 "$ROOT/scripts/verify/with-lock.py" "$name" "$area" -- "${BASH:-bash}" "$0" "$@"
}
