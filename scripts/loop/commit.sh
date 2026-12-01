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
lock="$STATE_DIR/loop.lock.d"; got=0
for i in $(seq 60); do mkdir "$lock" 2>/dev/null && { got=1; break; }; sleep 1; done
[ $got = 1 ] || die "loop のロックを 60 秒取れない（${lock} が残っていれば前回の異常終了の可能性。持ち主の処理が終わっているのを確かめてから消す）"
add_cleanup "rmdir '$lock' 2>/dev/null"
cd "$LOOP_DIR"
for p in "$@"; do [[ "$p" != /* && "$p" != *..* ]] || die "パスは loop からの相対で: $p"; done
python3 "$ROOT/scripts/loop/features-guard.py" "$LOOP_DIR" HEAD || die "features.json の改変検査に失敗"
for x in "$@"; do [ "$x" = "state/decisions.md" ] && die "decisions.md は scripts/loop/decide.sh で追記する（採番と追記をロックの中で行うため）"; done
git add -- "$@"
git diff --cached --quiet && { echo "[loop] 変更なし"; exit 0; }
git commit -q -m "loop: $msg" -- "$@"
pushed=0
for i in 1 2 3; do git push -q origin loop && { pushed=1; break; }; git pull -q --rebase --autostash origin loop || true; done
[ $pushed = 1 ] || die "loop を push できない（コミットはローカルにある。ネットワーク・競合を確認して scripts/loop/commit.sh を再実行）" 4
echo "[loop] committed: $msg"
