#!/usr/bin/env bash
# ハーネス自身の検査: ガードが止めるべきものを止め、通すべきものを通すか。承認・予算の検査が拒否するか。
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; G="$ROOT/scripts/guard/bash-guard.py"; fail=0
expect() {  # $1=block|allow $2=command
  python3 "$G" --cmd "$2" >/dev/null 2>&1; rc=$?
  if { [ "$1" = block ] && [ $rc = 2 ]; } || { [ "$1" = allow ] && [ $rc = 0 ]; }; then :; else echo "  NG guard ($1): $2"; fail=1; fi
}
expect block "git push --force origin epic/E-001"
expect block "git push -f"
expect block "git commit --no-verify -m x"
expect block "supabase db push"
expect block "supabase db reset --linked"
expect block "supabase functions deploy send-push"
expect block "supabase link --project-ref abc"
expect block "gh pr merge 3 --squash"
expect block "xcodebuild -exportArchive -archivePath x"
expect block "echo 'A-9 | kind=merge' >> loop/approvals.md"
expect block "claude --bare -p hi"
expect allow "scripts/release/db-push.sh A-001"
expect allow "scripts/release/merge.sh A-001 12"
expect allow "supabase db reset --local"
expect allow "supabase test db"
expect allow "git push -u origin epic/E-001"
expect allow "gh pr create --base main"
# 承認検査: 承認が無ければ拒否（exit 3）
tmp=$(mktemp); printf 'A-001 | kind=merge | epic=E-1 | sha=%040d | amount_usd=- | by=someone | 2026-12-01T00:00:00+09:00\n' 0 > "$tmp"
APPROVALS_FILE="$tmp" bash -c "source '$ROOT/scripts/release/lib.sh'; check_approval A-001 merge" >/dev/null 2>&1
[ $? = 3 ] || { echo "  NG release: PMO 以外の承認を拒否しない"; fail=1; }
APPROVALS_FILE="$tmp" bash -c "source '$ROOT/scripts/release/lib.sh'; check_approval A-404 merge" >/dev/null 2>&1
[ $? = 3 ] || { echo "  NG release: 存在しない承認を拒否しない"; fail=1; }
rm -f "$tmp"
# 予算: 未設定なら拒否
"$ROOT/scripts/ai/run" --service test --estimate-usd 0.01 -- true >/dev/null 2>&1
[ $? = 3 ] || { echo "  NG ai/run: 予算未設定で拒否しない"; fail=1; }
# 機能リスト: passes=true には evidence が必須
python3 - "$ROOT/loop/features.json" <<'PY' || fail=1
import json,sys
d=json.load(open(sys.argv[1]))
bad=[f["id"] for f in d["features"] if f.get("passes") and not f.get("evidence")]
if bad: print("  NG features.json: evidence なしの passes=true", bad); sys.exit(1)
PY
[ $fail = 0 ] && echo "harness self-test: ok" || { echo "harness self-test: FAIL"; exit 1; }
