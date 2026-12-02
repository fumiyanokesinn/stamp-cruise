#!/usr/bin/env bash
# 試作品の合格判定（テストは回さない）: 秘密情報の検査 + 指定した領域が組み立てられるか。
# usage: scripts/verify/check.sh [db|core|app|assets]...（領域は変更したものだけ渡す。無ければ秘密情報の検査だけ）
set -uo pipefail
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
gitleaks git --no-banner --redact . || { echo "CHECK: FAIL gitleaks（履歴）"; exit 1; }
"$ROOT/scripts/verify/gitleaks-worktree.sh" "$ROOT" || { echo "CHECK: FAIL gitleaks（作業ツリー）"; exit 1; }
for a in "$@"; do
  case "$a" in db|core|app|assets) ;; *) echo "CHECK: FAIL 不明な領域 ${a}"; exit 1;; esac
  BUILD_ONLY=1 "$ROOT/scripts/verify/$a.sh" || { echo "CHECK: FAIL ${a}"; exit 1; }
done
echo "CHECK: PASS（gitleaks ${*}）"
