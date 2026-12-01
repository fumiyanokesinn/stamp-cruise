# shellcheck shell=bash
# 共通: リポジトリの場所、PMO の作業場所の判定、承認（GitHub commit status）の読み取り
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MAIN_CHECKOUT="$HOME/Workspace/stamp-cruise"      # PMO の作業場所（メイン checkout、ブランチ main）
LOOP_DIR="$HOME/Workspace/stamp-cruise-loop"      # ループ状態（ブランチ loop）
STATE_DIR="$HOME/.local/state/stamp-cruise"       # 台帳・ガード記録（git 管理外、全 worktree 共通）
APPROVAL_CONTEXT="pmo/approval"
CLEANUPS=()   # 終了時の後始末。trap を上書きせず add_cleanup で積む
run_cleanups() { local rc=$? c; for c in "${CLEANUPS[@]:-}"; do if [ -n "$c" ]; then eval "$c" || true; fi; done; exit "$rc"; }   # 終了コードを保つ
trap run_cleanups EXIT
add_cleanup() { CLEANUPS+=("$1"); }
die() { echo "[$(basename "$0")] REFUSED: $*" >&2; exit "${2:-3}"; }

require_pmo_checkout() {  # PMO の作業場所（メイン checkout・main ブランチ）から実行されていること
  local top br
  top=$(git rev-parse --show-toplevel 2>/dev/null) || die "git リポジトリの外"
  br=$(git rev-parse --abbrev-ref HEAD)
  [ "$top" = "$MAIN_CHECKOUT" ] && [ "$br" = "main" ] || die "PMO の作業場所（$MAIN_CHECKOUT, main）からだけ実行できる（今: $top, ${br}）"
}

repo_slug() { gh repo view --json nameWithOwner -q .nameWithOwner; }

approved_kinds() {  # $1=sha → 承認された kinds（カンマ区切り）。無ければ空
  gh api "repos/$(repo_slug)/commits/$1/statuses" \
    --jq "[.[] | select(.context==\"$APPROVAL_CONTEXT\")][0] | select(.state==\"success\") | .description" 2>/dev/null \
    | sed -nE 's/.*kinds=([a-z,-]+).*/\1/p'
}

require_kind() {  # $1=sha $2=kind
  local k; k=$(approved_kinds "$1") || die "承認の取得に失敗（ネットワーク・gh 認証を確認）" 4
  [[ ",$k," == *",$2,"* ]] || die "SHA ${1:0:8} に $2 の PMO 承認が無い（承認済み: ${k:-なし}）"
}

load_cred() {  # $1=service → ADMIN_USER / ADMIN_PASSWORD（値は出力しない）
  unset ADMIN_USER ADMIN_PASSWORD
  command -v get-credentials >/dev/null || die "get-credentials が無い" 5
  local c; c=$(get-credentials "$1" 2>/dev/null) || die "認証情報 $1 が Keychain に無い（user が setup-keychain $1 で登録）" 5
  eval "$c"
  [ -n "${ADMIN_PASSWORD:-}" ] || die "認証情報 $1 が空" 5
}

with_sha_worktree() {  # $1=sha → 承認 SHA の一時 worktree を作って cd する（ローカル main の状態に依存しない）。終了時に消す
  local wt; wt=$(mktemp -d)/w
  git -C "$MAIN_CHECKOUT" worktree add -q --detach "$wt" "$1"
  add_cleanup "git -C '$MAIN_CHECKOUT' worktree remove --force '$wt' 2>/dev/null || true"
  cd "$wt"
}

check_released_sha() {  # $1=sha → origin/main の内容が承認 SHA と同じであること（マージ済みであること）
  git -C "$MAIN_CHECKOUT" fetch -q origin || die "git fetch に失敗" 4
  git -C "$MAIN_CHECKOUT" diff --quiet origin/main "$1" || die "origin/main の内容が承認 SHA ${1:0:8} と一致しない（未マージか、main が先に進んだ）"
}

release_env() {  # config/release.env を shell として実行せず、KEY="value" の行だけを読む（関数定義などを持ち込ませない）
  local k v
  while IFS='=' read -r k v; do
    [[ "$k" =~ ^[A-Z_]+$ ]] || continue
    v="${v%%#*}"; v="${v//\"/}"; v="$(echo "$v" | tr -d '[:space:]')"
    [[ "$v" =~ ^[A-Za-z0-9._-]*$ ]] || die "release.env の ${k} の値が不正"
    printf -v "$k" '%s' "$v"; export "${k?}"
  done < ./config/release.env
}
