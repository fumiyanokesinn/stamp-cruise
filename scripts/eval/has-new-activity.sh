#!/usr/bin/env bash
# Orca automation の precheck。<stamp ファイル> の時刻以降に stamp-cruise のセッション・loop・main に動きがあれば exit 0（起動する）、無ければ exit 1（起動しない）。
# usage: has-new-activity.sh <audits|evaluations>
set -uo pipefail
L="$HOME/Workspace/stamp-cruise-loop"; stamp="$L/$1/last.json"
[ -f "$stamp" ] || exit 0
since=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['until'])" "$stamp" 2>/dev/null) || exit 0
ref=$(mktemp); trap 'rm -f "$ref"' EXIT
python3 -c "import os,sys,datetime as d; t=d.datetime.fromisoformat(sys.argv[1].replace('Z','+00:00')).timestamp(); open(sys.argv[2],'a').close(); os.utime(sys.argv[2],(t,t))" "$since" "$ref"
[ -n "$(find "$HOME"/.claude/projects/*stamp-cruise* -name '*.jsonl' -newer "$ref" 2>/dev/null | head -1)" ] && exit 0
[ -n "$(find "$HOME/.codex/sessions" -name '*.jsonl' -newer "$ref" 2>/dev/null | xargs grep -l 'stamp-cruise' 2>/dev/null | head -1)" ] && exit 0
git -C "$L" fetch -q origin 2>/dev/null; [ -n "$(git -C "$L" log origin/loop --since="$since" --format=%H -- . ':(exclude)audits' ':(exclude)evaluations' | head -1)" ] && exit 0
[ -n "$(git -C "$L" log origin/main --since="$since" --format=%H | head -1)" ] && exit 0
exit 1
