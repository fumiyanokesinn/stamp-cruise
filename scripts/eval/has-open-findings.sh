#!/usr/bin/env bash
# Harness PMO の precheck。未対応のハーネス指摘があれば exit 0
f="$HOME/Workspace/stamp-cruise-loop/state/harness-findings.md"
git -C "$HOME/Workspace/stamp-cruise-loop" pull -q --rebase origin loop 2>/dev/null
[ -f "$f" ] && grep -qE '\| status=(open|in_progress|ready_for_approval) \|' "$f"
