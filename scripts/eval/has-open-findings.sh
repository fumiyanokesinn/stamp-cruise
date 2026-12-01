#!/usr/bin/env bash
# Harness PMO の precheck。未対応のハーネス指摘があれば exit 0
f="$HOME/Workspace/stamp-cruise-loop/state/harness-findings.md"
git -C "$HOME/Workspace/stamp-cruise-loop" pull -q --rebase origin loop 2>/dev/null
[ -f "$f" ] && grep -qE '\| status=open \|' "$f"   # 承認待ち・作業中だけなら起動しない（やることが無い）
