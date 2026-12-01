#!/usr/bin/env bash
# PR を squash merge する。usage: merge.sh <A-id> <PR番号>
# PR の head が承認 SHA と一致し、CI が green のときだけ実行する
source "$(dirname "$0")/lib.sh"
[ $# = 2 ] || die "usage: merge.sh <A-id> <PR>"
check_approval "$1" merge
head=$(gh pr view "$2" --json headRefOid -q .headRefOid)
[ "$head" = "$APPROVED_SHA" ] || die "PR #$2 の head ${head:0:8} が承認 SHA ${APPROVED_SHA:0:8} と違う"
gh pr checks "$2" --required >/dev/null 2>&1 || gh pr checks "$2" >/dev/null || die "PR #$2 の CI が green ではない"
gh pr merge "$2" --squash --delete-branch --match-head-commit "$APPROVED_SHA"
echo "[release] merged PR #$2 ($1, ${APPROVED_SHA:0:8})"
