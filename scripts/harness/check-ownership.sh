#!/usr/bin/env bash
# メンバーの成果を取り込む前に、変更したパスが Task spec の Ownership に収まっているかを検査する（取り込み後に sandbox 外で
# make verify を実行するので、Codex が検証の仕組みそのもの（Makefile・scripts・CI・hook 設定）を書き換えていないことを先に確かめる）。
# usage: check-ownership.sh [--harness] <base> <member-branch> <許可するパスの接頭辞>...
#   --harness: ハーネスの変更タスク（Harness PMO が出すもの）。ハーネスの保護パスも Ownership にあれば許す（強制層は approve.sh が user 承認を要求する）
set -euo pipefail
harness=0; [ "${1:-}" = "--harness" ] && { harness=1; shift; }
[ $# -ge 3 ] || { echo "usage: check-ownership.sh [--harness] <base> <branch> <prefix>..." >&2; exit 3; }
base="$1"; br="$2"; shift 2
H="$HOME/Workspace/stamp-cruise-harness"
prot=$(grep -v '^#' "$H/harness/enforcement-paths.txt" | sed '/^$/d'; printf '%s\n' Makefile scripts/ harness/ config/ .claude/ .github/ .pre-commit-config.yaml AGENTS.md CLAUDE.md docs/)
bad=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  ok=0; for p in "$@"; do [[ "$f" == "$p"* ]] && ok=1; done
  [ $ok = 1 ] || { echo "OWNERSHIP NG: ${f}（許可: ${*}）"; bad=1; continue; }
  [ $harness = 1 ] && continue
  while IFS= read -r q; do [[ "$f" == "$q"* ]] && { echo "PROTECTED NG: $f はメンバーが変えてはいけない（ハーネス。変えるならハーネス PMO の --harness タスクで）"; bad=1; }; done <<< "$prot"
done < <(git diff --no-renames --name-only "$base...$br")
[ $bad = 0 ] && echo "ownership: ok" || exit 1
