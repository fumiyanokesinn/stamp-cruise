#!/usr/bin/env bash
# PMO の承認。QA PASS 済みの SHA に GitHub commit status（pmo/approval）を付け、ループ状態に記録する。
# usage: scripts/pmo/approve.sh <E-xxx> <sha40> <kinds: merge[,db-push][,functions][,testflight]>
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 3 ] || die "usage: approve.sh <E-xxx> <sha> <kinds>"
epic="$1"; sha="$2"; kinds="$3"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "sha は 40 桁"
[[ "$kinds" =~ ^(merge|db-push|functions|testflight)(,(merge|db-push|functions|testflight))*$ ]] || die "kinds が不正: $kinds"
require_pmo_checkout
git fetch -q origin
git cat-file -e "$sha^{commit}" 2>/dev/null || die "SHA $sha が origin に無い（PM/QA が push していない）"
gh api -X POST "repos/$(repo_slug)/statuses/$sha" -f state=success -f context="$APPROVAL_CONTEXT" \
  -f description="kinds=$kinds epic=$epic" >/dev/null
n=$(grep -cE '^A-[0-9]+ ' "$LOOP_DIR/state/approvals.md" || true); id=$(printf "A-%03d" $((n + 1)))
echo "$id | kinds=$kinds | epic=$epic | sha=$sha | by=PMO | $(date -Iseconds)" >> "$LOOP_DIR/state/approvals.md"
"$ROOT/scripts/loop/commit.sh" "approve $epic ($id)"
echo "[approve] $id $epic ${sha:0:8} kinds=$kinds"
