#!/usr/bin/env bash
# PMO の承認。QA PASS 済みの SHA に GitHub commit status（pmo/approval）を付け、ループ状態に記録する。
# usage: scripts/pmo/approve.sh <E-xxx|H-xxx> <sha40> <kinds: merge[,db-push][,functions][,testflight]> [--user-approved <D-xxx>]
# 強制層（harness/enforcement-paths.txt）に触れる差分は、state/decisions.md に D 行（by: user または PMO）があり、
# その行に対象の ID（H-xxx）と SHA 先頭 8 桁が書かれていることが必須（記録を残すため）。
# 画面の確認ダイアログは D-060 (user)「強制層みたいなやつ撤廃していいよ」により廃止（H-061）。
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 3 ] || [ $# = 5 ] || die "usage: approve.sh <E-xxx|H-xxx> <sha> <kinds> [--user-approved <D-xxx>]"
epic="$1"; sha="$2"; kinds="$3"; user_d=""
[ $# = 5 ] && { [ "$4" = "--user-approved" ] || die "4番目の引数は --user-approved"; user_d="$5"; }
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "sha は 40 桁"
[[ "$kinds" =~ ^(merge|db-push|functions|testflight)(,(merge|db-push|functions|testflight))*$ ]] || die "kinds が不正: $kinds"
require_pmo_checkout
git fetch -q origin
git cat-file -e "$sha^{commit}" 2>/dev/null || die "SHA $sha が origin に無い（PM/QA が push していない）"
enf=$(git diff --no-renames --name-only "origin/main...$sha" | grep -F -f <(grep -v '^#' "$ROOT/harness/enforcement-paths.txt" | sed '/^$/d') || true)
if [ -n "$enf" ]; then
  [ -n "$user_d" ] || die "強制層に触れる変更（$(echo "$enf" | head -3 | tr '\n' ' ')）。決定 D-xxx を --user-approved で渡す"
  line=$(grep -E "^- ${user_d} \((user|PMO)[,)]" "$LOOP_DIR/state/decisions.md" || true)
  [ -n "$line" ] || die "${user_d} が state/decisions.md に by: user / PMO で無い"
  [[ "$line" == *"$epic"* && "$line" == *"${sha:0:8}"* ]] || die "${user_d} に ${epic} と SHA ${sha:0:8} が書かれていない（この変更への決定ではない）"
fi
gh api -X POST "repos/$(repo_slug)/statuses/$sha" -f state=success -f context="$APPROVAL_CONTEXT" \
  -f description="kinds=$kinds epic=$epic${user_d:+ user=$user_d}" >/dev/null
n=$(grep -cE '^A-[0-9]+ ' "$LOOP_DIR/state/approvals.md" || true); id=$(printf "A-%03d" $((n + 1)))
echo "$id | kinds=$kinds | epic=$epic | sha=$sha | user=${user_d:--} | by=PMO | $(date -Iseconds)" >> "$LOOP_DIR/state/approvals.md"
"$ROOT/scripts/loop/commit.sh" "approve $epic ($id)" state/approvals.md
echo "[approve] $id $epic ${sha:0:8} kinds=$kinds"
