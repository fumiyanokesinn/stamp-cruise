#!/usr/bin/env bash
# 承認済みブランチを出荷する（PMO が実行）。PR → CI の登録と完了を待つ → 最新 main を含むか → squash merge → 承認された本番反映。
# usage: scripts/release/ship.sh <E-xxx|H-xxx> <branch> [--supersedes <未完了の古いブランチ>]
#   --supersedes: 本番反映が失敗（20）した出荷を、QA・承認済みの修正版で置き換えるときだけ使う。古い出荷は superseded として閉じる
# 終了コード（PMO の対応は pmo SKILL.md の表）:
#   0 完了 / 3 前提不成立（使い方・作業場所）/ 4 GitHub に届かない（認証・ネットワーク。時間をおいて再実行）
#   10 CI 失敗 / 11 main が先に進んだ / 12 承認なし / 13 マージ不可（上記以外。理由を表示）
#   14 別の出荷の本番反映が未完了（それを先に完了させる）
#   20 マージ後の本番反映に失敗（user に報告。直ったら同じ引数で再実行すると、マージ済みを検出して反映から再開する）
# 記録: ~/.local/state/stamp-cruise/releases.jsonl（merged / deployed:<kind> / done）
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 2 ] || [ $# = 4 ] || die "usage: ship.sh <E-xxx|H-xxx> <branch> [--supersedes <old-branch>]"
epic="$1"; br="$2"; sup=""
[ $# = 4 ] && { [ "$3" = "--supersedes" ] || die "3番目の引数は --supersedes"; sup="$4"; }
require_pmo_checkout
git fetch -q origin || die "git fetch に失敗" 4
rec() { mkdir -p "$STATE_DIR"; printf '{"at":"%s","epic":"%s","branch":"%s","sha":"%s","event":"%s"}\n' "$(date -Iseconds)" "$epic" "$br" "$1" "$2" >> "$STATE_DIR/releases.jsonl"; }
done_ev() { grep -F "\"sha\":\"$1\"" "$STATE_DIR/releases.jsonl" 2>/dev/null | grep -qF "\"event\":\"$2\""; }
# 再実行: 同じブランチでマージ済み・未完了のものがあれば、マージを飛ばして反映から再開する
# （別のブランチ＝直した SHA で出し直した場合は、新しい SHA として最初から扱う）
prev=$(grep -F "\"branch\":\"$br\"" "$STATE_DIR/releases.jsonl" 2>/dev/null | grep -F '"event":"merged"' | tail -1 | sed -E 's/.*"sha":"([0-9a-f]{40})".*/\1/' || true)
# merge の実行中に止まって記録が無い場合: GitHub 上でこのブランチの PR がマージ済みなら、その head を記録してから再開する
if [ -z "$prev" ]; then
  mh=$(gh pr list --head "$br" --base main --state merged --json headRefOid,isCrossRepository -q '[.[] | select(.isCrossRepository == false)][0].headRefOid // empty' 2>/dev/null) || die "マージ済み PR の確認に失敗（gh 認証・ネットワーク）" 4
  if [ -n "$mh" ]; then prev="$mh"; rec "$prev" merged; fi
fi
# 別のエピックの本番反映が未完了なら、新しい出荷をしない（main が進むと、その反映を再開できなくなるため）
pending=$(python3 - "$STATE_DIR/releases.jsonl" "$br" <<'PY' 2>/dev/null || true
import json, sys
st = {}
try:
    for l in open(sys.argv[1]):
        r = json.loads(l); st.setdefault(r["sha"], {"branch": r.get("branch"), "ev": set()})["ev"].add(r["event"])
except FileNotFoundError: pass
print(" ".join(v["branch"] or k[:8] for k, v in st.items() if "merged" in v["ev"] and not ({"done", "superseded"} & v["ev"]) and v["branch"] != sys.argv[2]))
PY
)
if [ -n "$sup" ]; then
  [[ " $pending " == *" $sup "* ]] || die "--supersedes の ${sup} は未完了の出荷ではない（未完了: ${pending:-なし}）"
  osha=$(grep -F "\"branch\":\"$sup\"" "$STATE_DIR/releases.jsonl" | grep -F '"event":"merged"' | tail -1 | sed -E 's/.*"sha":"([0-9a-f]{40})".*/\1/')
  okinds=$(approved_kinds "$osha") || die "古い出荷の承認の取得に失敗（gh 認証・ネットワーク）" 4
  old_left=""   # 古い出荷で承認されていて、まだ反映していない kinds（修正版の承認に全部含まれていなければならない）
  for k in db-push functions testflight; do
    [[ ",$okinds," == *",$k,"* ]] && ! done_ev "$osha" "deployed:$k" && old_left="$old_left $k"
  done
  echo "[ship] ${sup}（${osha:0:8}）の未完了の反映（${old_left:- なし}）を、この出荷で置き換える（superseded の記録は、この出荷のマージ後）"
  pending=$(echo " $pending " | sed "s# $sup # #; s/^ *//; s/ *$//")
fi
[ -z "$pending" ] || die "本番反映が未完了の出荷がある（${pending}）。それを先に同じ引数で再実行して完了させる。原因がコードで修正版を出すなら --supersedes <そのブランチ>（20 が解決しなければ user に報告）" 14
if [ -n "$prev" ] && ! done_ev "$prev" done; then
  sha="$prev"; kinds=$(approved_kinds "$sha") || die "承認の取得に失敗（gh 認証・ネットワーク）" 4
  echo "[ship] 再開: ${sha:0:8} はマージ済み。未完了の本番反映から続ける"
else
sha=$(git rev-parse "origin/$br" 2>/dev/null) || die "origin/$br が無い"
kinds=$(approved_kinds "$sha") || die "承認の取得に失敗（gh 認証・ネットワーク）" 4
[[ ",$kinds," == *",merge,"* ]] || die "SHA ${sha:0:8} に merge の PMO 承認が無い（${kinds:-なし}）" 12
for k in ${old_left:-}; do
  [[ ",$kinds," == *",$k,"* ]] || die "修正版 ${sha:0:8} の承認に、置き換える出荷の未反映分 ${k} が無い。approve.sh で ${k} を含めて承認し直す" 12
done
git merge-base --is-ancestor origin/main "$sha" || die "origin/$br が最新の main を含まない。PM に main の取り込みを指示し、QA からやり直す" 11
# fork からの同名ブランチの PR を拾わない（同じリポジトリのブランチだけ）
pr=$(gh pr list --head "$br" --base main --state open --json number,isCrossRepository -q '[.[] | select(.isCrossRepository == false)][0].number // empty' 2>/dev/null) || die "gh pr list に失敗（gh 認証・ネットワーク）" 4
if [ -z "$pr" ]; then
  body=$(mktemp); printf 'Epic: %s\nApproved SHA: %s\nKinds: %s\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n' "$epic" "$sha" "$kinds" > "$body"
  out=$(gh pr create --base main --head "$br" --title "$epic" --body-file "$body" 2>&1) || { rm -f "$body"; die "PR を作れない: ${out}" 4; }
  rm -f "$body"; pr=$(printf '%s' "$out" | sed -nE 's#.*/pull/([0-9]+).*#\1#p')
  [ -n "$pr" ] || die "PR を作れない" 4
fi
echo "[ship] PR #$pr"
# CI（ci-success）が登録されるまで待つ（最大 30 分。ci-success は前段の job の後に登録されることがある）。
# 登録前に --watch すると完了済みの pmo/approval だけを見て抜けるため
for i in $(seq 180); do
  gh pr checks "$pr" --json name -q '.[].name' 2>/dev/null | grep -qx 'ci-success' && break
  sleep 10
done
gh pr checks "$pr" --json name -q '.[].name' 2>/dev/null | grep -qx 'ci-success' || die "ci-success が 30 分たっても登録されない（Actions の状態を確認）" 4
gh pr checks "$pr" --watch --interval 20 >/dev/null 2>&1 || true
state=$(gh pr checks "$pr" --json name,state -q '.[] | select(.name=="ci-success") | .state' 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
case "$state" in
  SUCCESS) ;;
  FAILURE|ERROR|CANCELLED|TIMED_OUT|ACTION_REQUIRED|STARTUP_FAILURE) gh pr checks "$pr" || true; die "PR #$pr の CI が失敗（ci-success=${state}）" 10 ;;
  *) die "CI が完了していない・状態不明（ci-success=${state:-空}）。時間をおいて再実行" 4 ;;
esac
if ! gh pr merge "$pr" --squash --match-head-commit "$sha"; then
  pst=$(gh pr view "$pr" --json state -q .state 2>/dev/null) || die "merge 後の PR 状態を取得できない（gh 認証・ネットワーク）。同じ引数で再実行すると、マージ済みなら記録して続行する" 4
  if [ "$pst" = "MERGED" ]; then echo "[ship] gh は失敗を返したが PR はマージ済み。続行"; else
  git fetch -q origin || die "git fetch に失敗（merge の失敗理由を判定できない）" 4
  git merge-base --is-ancestor origin/main "$sha" || die "main が先に進んだ" 11
  ms=$(gh pr view "$pr" --json mergeStateStatus -q .mergeStateStatus 2>/dev/null || echo "?")
  die "merge に失敗（mergeStateStatus=${ms}）" 13
  fi
fi
rec "$sha" merged
if [ -n "$sup" ]; then br_save="$br"; br="$sup"; rec "$osha" superseded; br="$br_save"; fi   # 修正版がマージされてから古い出荷を閉じる
git push -q origin --delete "$br" 2>/dev/null || true
git fetch -q origin 2>/dev/null || true   # マージ後は止めない（本番反映側が自分で fetch して検査する）
git merge -q --ff-only origin/main 2>/dev/null || echo "[ship] 注意: ローカル main を進められない（本番反映は承認 SHA の一時 worktree で行うので続行）"
echo "[ship] merged PR #$pr"
fi
for k in db-push functions testflight; do
  [[ ",$kinds," == *",$k,"* ]] || continue
  done_ev "$sha" "deployed:$k" && { echo "[ship] $k は反映済み"; continue; }
  "$ROOT/scripts/release/$k.sh" "$sha" || die "マージ後の $k に失敗。本番と main がずれている。user に報告" 20
  rec "$sha" "deployed:$k"
done
rec "$sha" done
echo "[ship] done $epic"
