#!/usr/bin/env bash
# ループ状態（ブランチ loop）をコミットして push する。誰が実行してもよいが、features.json の改変検査を通す。
# usage: scripts/loop/commit.sh "<メッセージ>"
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 1 ] || die "usage: commit.sh <message>"
cd "$LOOP_DIR"
git pull -q --rebase origin loop 2>/dev/null || true
python3 "$ROOT/scripts/loop/features-guard.py" "$LOOP_DIR" HEAD || die "features.json の改変検査に失敗"
git add -A
git diff --cached --quiet && { echo "[loop] 変更なし"; exit 0; }
git commit -q -m "loop: $1"
for i in 1 2 3; do git push -q origin loop && break; git pull -q --rebase origin loop; done
echo "[loop] committed: $1"
