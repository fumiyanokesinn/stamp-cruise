#!/usr/bin/env bash
# 承認済みブランチを出荷する（PMO が実行）。PR 作成 → CI green → main を含むか確認 → squash merge → 承認された本番反映。
# usage: scripts/release/ship.sh <E-xxx> <branch>
# 終了コード: 0 完了 / 3 前提不成立 / 10 CI 失敗 / 11 main が先に進んだ（ブランチ更新→QA から）/ 12 承認なし / 20 マージ後の本番反映に失敗（user に報告）
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 2 ] || die "usage: ship.sh <E-xxx> <branch>"
epic="$1"; br="$2"
require_pmo_checkout
git fetch -q origin
sha=$(git rev-parse "origin/$br") || die "origin/$br が無い"
kinds=$(approved_kinds "$sha"); [ -n "$kinds" ] || die "SHA ${sha:0:8} に PMO 承認が無い" 12
[[ ",$kinds," == *",merge,"* ]] || die "merge の承認が無い（${kinds}）" 12
git merge-base --is-ancestor origin/main "$sha" || die "origin/$br が最新の main を含まない。PM に main の取り込みを指示し、QA からやり直す" 11
pr=$(gh pr list --head "$br" --base main --state open --json number -q '.[0].number')
if [ -z "$pr" ]; then
  body=$(mktemp); printf 'Epic: %s\nApproved SHA: %s\nKinds: %s\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n' "$epic" "$sha" "$kinds" > "$body"
  pr=$(gh pr create --base main --head "$br" --title "$epic" --body-file "$body" | sed -nE 's#.*/pull/([0-9]+).*#\1#p'); rm -f "$body"
fi
echo "[ship] PR #$pr"
gh pr checks "$pr" --watch --fail-fast >/dev/null 2>&1 || { gh pr checks "$pr" || true; die "PR #$pr の CI が失敗" 10; }
gh pr merge "$pr" --squash --match-head-commit "$sha" || die "merge に失敗（main が進んだ可能性）" 11
git push -q origin --delete "$br" 2>/dev/null || true
git pull -q --ff-only origin main
echo "[ship] merged PR #$pr → $(git rev-parse --short HEAD)"
for k in db-push functions testflight; do
  [[ ",$kinds," == *",$k,"* ]] || continue
  "$ROOT/scripts/release/$k.sh" "$sha" || die "マージ後の $k に失敗。本番とmainがずれている。user に報告" 20
done
echo "[ship] done $epic"
