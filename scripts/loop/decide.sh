#!/usr/bin/env bash
# 決定を state/decisions.md に追記する唯一の手段。採番（D-xxx）・追記・コミットを 1 つのロックの中で行うので、
# 並列に動く役割どうしで番号が重複したり、書きかけが混ざったりしない。
# usage: scripts/loop/decide.sh "<by。例: PMO / iOS PM / PdM provisional / user>" "<本文>"
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 2 ] || die "usage: decide.sh <by> <本文>"
by="$1"; body="$2"
[[ "$by$body" != *[$'\n\r']* ]] || die "by と本文に改行は入れられない（1 回の追記は 1 行）"
mkdir -p "$STATE_DIR"
lock="$STATE_DIR/loop.lock.d"; got=0
for i in $(seq 60); do mkdir "$lock" 2>/dev/null && { got=1; break; }; sleep 1; done
[ $got = 1 ] || die "loop のロックを 60 秒取れない"
add_cleanup "rmdir '$lock' 2>/dev/null"
cd "$LOOP_DIR"
git fetch -q --no-write-fetch-head origin +refs/heads/loop:refs/remotes/origin/loop \
  && git rebase -q --autostash refs/remotes/origin/loop \
  || die "loop の pull に失敗 (git rc=$?)" 4
dirty=$(git status --porcelain -- state/decisions.md) || die "decisions.md の状態を確認できない (git rc=$?)" 4
[ -z "$dirty" ] || die "decisions.md に未コミットの変更がある。直接編集した役割に確認する"
n=$(grep -oE '^- D-[0-9]+' state/decisions.md | sed 's/- D-//' | sort -n | tail -1); id=$(printf "D-%03d" $((10#${n:-0} + 1)))
printf -- '- %s (%s, %s): %s\n' "$id" "$by" "$(date +%Y-%m-%d)" "$body" >> state/decisions.md
git add -- state/decisions.md && git commit -q -m "loop: decide $id ($by)" -- state/decisions.md
pushed=0; for i in 1 2 3; do
  git push -q origin loop && { pushed=1; break; }
  git fetch -q --no-write-fetch-head origin +refs/heads/loop:refs/remotes/origin/loop \
    && git rebase -q --autostash refs/remotes/origin/loop \
    || { git rebase --abort 2>/dev/null || true; }
done
[ $pushed = 1 ] || { echo "$id"; die "loop を push できない（${id} はローカルにコミット済み）" 4; }
echo "$id"
