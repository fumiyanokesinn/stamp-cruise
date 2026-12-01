#!/usr/bin/env bash
# 1回上限を超える有料 AI 呼び出しの承認（1回限り有効）。usage: approve-spend.sh <usd> <E-xxx> <理由>
# 理由は空白なしの1語で（ガードが引用符と空白を区切りとして扱うため。例: ハミー三面図_高解像度）
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 3 ] || die "usage: approve-spend.sh <usd> <E-xxx> <理由>"
[[ "$1" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "usd が不正"
require_pmo_checkout
mkdir -p "$STATE_DIR"
n=$(grep -cE '^S-[0-9]+ ' "$LOOP_DIR/state/approvals.md" || true); id=$(printf "S-%03d" $((n + 1)))
python3 -c "import json,sys,datetime; print(json.dumps({'id':sys.argv[1],'usd':float(sys.argv[2]),'epic':sys.argv[3],'at':datetime.datetime.now().astimezone().isoformat()}))" "$id" "$1" "$2" >> "$STATE_DIR/spend-approvals.jsonl"
echo "$id | kind=spend | amount_usd=$1 | epic=$2 | reason=$3 | by=PMO | $(date -Iseconds)" >> "$LOOP_DIR/state/approvals.md"
"$ROOT/scripts/loop/commit.sh" "approve spend $id" state/approvals.md
echo "[approve-spend] $id \$$1"
