#!/usr/bin/env bash
# ループ状態（ブランチ loop）の、指定したパスだけをコミットして push する。複数の役割が同じ worktree を使うので、
# 他の役割の書きかけを巻き込まないよう `git add -A` はしない。ロックで直列化し、features.json の改変検査を通す。
# usage: scripts/loop/commit.sh "<メッセージ>" <loop からの相対パス>...
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# -ge 2 ] || die "usage: commit.sh <message> <path>...（書いたファイルだけを渡す）"
msg="$1"; shift
mkdir -p "$STATE_DIR"
# macOS には flock(1) が無いので mkdir のロックを使う（最大 60 秒待つ）
lock="$STATE_DIR/loop.lock.d"; for i in $(seq 60); do mkdir "$lock" 2>/dev/null && break; sleep 1; done
[ -d "$lock" ] || die "loop のロックを取れない（$lock が残っていれば前回の異常終了。中身を確認して消す）"
trap 'rmdir "$lock" 2>/dev/null' EXIT
cd "$LOOP_DIR"
for p in "$@"; do [[ "$p" != /* && "$p" != *..* ]] || die "パスは loop からの相対で: $p"; done
python3 "$ROOT/scripts/loop/features-guard.py" "$LOOP_DIR" HEAD || die "features.json の改変検査に失敗"
git add -- "$@"
git diff --cached --quiet && { echo "[loop] 変更なし"; exit 0; }
git commit -q -m "loop: $msg" -- "$@"
for i in 1 2 3; do git push -q origin loop && break; git pull -q --rebase --autostash origin loop; done
echo "[loop] committed: $msg"
