# shellcheck shell=bash
# 承認検査: origin/main の loop/approvals.md に kind と SHA が一致する PMO の行があること。
# 本番反映前は、origin/main の内容（loop/ docs/ 以外）が承認 SHA と同じであること。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# 承認は origin/main にコミット済みのものだけ有効（作業ツリーの書き換えでは通らない）
approvals() { if [ -n "${APPROVALS_FILE:-}" ]; then cat "$APPROVALS_FILE"; else git -C "$ROOT" fetch -q origin main && git -C "$ROOT" show origin/main:loop/approvals.md; fi; }
die() { echo "[release] REFUSED: $*" >&2; exit 3; }

check_approval() {  # $1=A-id $2=kind
  local id="$1" kind="$2" line sha
  line=$(approvals | grep -E "^${id} \| kind=${kind} \|" || true)
  [ -n "$line" ] || die "${id} (kind=${kind}) が origin/main の loop/approvals.md に無い"
  echo "$line" | grep -q "| by=PMO |" || die "${id} は PMO の承認ではない"
  sha=$(echo "$line" | sed -E 's/.*\| sha=([0-9a-f]{40}) \|.*/\1/')
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "${id} の sha が不正"
  APPROVED_SHA="$sha"
}

check_main_matches() {  # 反映前: origin/main の内容（loop/ docs/ を除く）が承認 SHA と同じ
  git -C "$ROOT" fetch -q origin main
  git -C "$ROOT" diff --quiet "origin/main" "$APPROVED_SHA" -- . ':(exclude)loop' ':(exclude)docs' \
    || die "origin/main の内容が承認 SHA ${APPROVED_SHA:0:8} と一致しない（未マージか、main が先に進んだ。epic を更新して QA からやり直す）"
}

load_cred() {  # $1=service → ADMIN_USER / ADMIN_PASSWORD（値は出力しない）
  command -v get-credentials >/dev/null || die "get-credentials が無い"
  eval "$(get-credentials "$1")" 2>/dev/null || die "認証情報 $1 が Keychain に無い（user が setup-keychain $1 で登録）"
}
