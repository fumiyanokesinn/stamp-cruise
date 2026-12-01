#!/usr/bin/env bash
# 役割ごとに「最後に読み込んだハーネスの版」と最新を比べる。usage: check-rev.sh <role-key>
# 出力: 最新の版。変わっていれば exit 10（呼んだ側は AGENTS.md・docs/org.md・自分の SKILL.md を正本から読み直し、mark-rev.sh で記録する）
set -euo pipefail
rev=$("$(dirname "$0")/sync.sh"); f="$HOME/.local/state/stamp-cruise/harness-rev-seen/$1"
echo "$rev"; [ -f "$f" ] && [ "$(cat "$f")" = "$rev" ] && exit 0; exit 10
