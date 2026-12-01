#!/usr/bin/env bash
# 正本を読み直したあとに、その版を記録する。usage: mark-rev.sh <role-key> <rev>
set -euo pipefail
d="$HOME/.local/state/stamp-cruise/harness-rev-seen"; mkdir -p "$d"; printf '%s' "$2" > "$d/$1"
